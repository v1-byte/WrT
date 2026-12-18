package com.frostbyte.wrt.overlay

import android.Manifest
import android.annotation.SuppressLint
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.GeomagneticField
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.wifi.ScanResult
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Surface
import android.view.WindowManager

/**
 * Pelacak arah sinyal WiFi untuk EME: kompas (sensor rotasi), kuat sinyal WiFi, dan posisi GPS.
 * Semua pengolahan di HP; tidak ada koneksi keluar. Hitungannya ada di [EmeDirection].
 *
 * Sumber kuat sinyal:
 *  - AP yang sedang tersambung: dibaca tiap [RSSI_POLL_MS] ms (tidak kena batas pemindaian).
 *  - AP lain: dari hasil pemindaian. Android membatasi pemindaian aplikasi (sekitar 4 kali per 2 menit di
 *    Android 9+), jadi AP yang tidak tersambung bergerak jauh lebih lambat dan mode Putar kurang cocok untuknya.
 *
 * Arah HP: bila HP dipegang tegak, arah yang dipakai adalah arah belakang HP (kamera); bila rata, arah atas HP.
 * Dikoreksi ke utara sejati bila posisi diketahui (deklinasi magnet).
 *
 * Belum dicoba di HP: sandbox pembuatan kode ini tidak punya Android SDK.
 */
internal class WifiDirectionFinder(
    ctx: Context,
    private val onState: (State) -> Unit,
    private val onNote: (String) -> Unit,
) {
    enum class Mode { SWEEP, WALK }

    class Ap(val ssid: String, val bssid: String, val rssi: Int, val freqMhz: Int, val connected: Boolean)

    class State(
        val mode: Mode,
        /** Arah HP (derajat dari utara sejati bila ada deklinasi), null bila sensor belum memberi data. */
        val headingDeg: Double?,
        val trueNorth: Boolean,
        val target: Ap?,
        val aps: List<Ap>,
        val sweep: EmeDirection.Sweep?,
        val source: EmeDirection.Source?,
        val sourceNote: String?,
        val myLat: Double?,
        val myLon: Double?,
        val sampleCount: Int,
        val sensorOk: Boolean,
    )

    private val app = ctx.applicationContext
    private val handler = Handler(Looper.getMainLooper())
    private val sm = app.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    private val wm = app.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
    private val lm = app.getSystemService(Context.LOCATION_SERVICE) as? LocationManager

    var mode: Mode = Mode.SWEEP
        private set
    var running = false
        private set

    private var headingRaw: Double? = null
    private var heading: Double? = null
    private var declination = 0.0
    private var haveDeclination = false
    private var myLat: Double? = null
    private var myLon: Double? = null
    private var sensorOk = false

    private var aps: List<Ap> = emptyList()
    private var targetBssid: String? = null
    private var userPicked = false
    private var scanSeenAt = 0L

    private val sweepSamples = ArrayList<EmeDirection.Sample>()
    private val walkSamples = ArrayList<EmeDirection.Sample>()
    private var sweepResult: EmeDirection.Sweep? = null
    private var source: EmeDirection.Source? = null
    private var sourceNote: String? = null
    private var lastLocateAt = 0L
    private var lastScanReqAt = 0L
    private var noScanNoted = false
    private var mockNoted = false

    val target: Ap? get() = aps.firstOrNull { it.bssid == targetBssid }
    val currentSource: EmeDirection.Source? get() = source

    // ---- Siklus hidup ----

    @SuppressLint("MissingPermission")
    fun start(): Boolean {
        if (running) return true
        if (app.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            onNote("Izin lokasi presisi belum diberikan. Android memintanya untuk membaca daftar WiFi.")
            return false
        }
        val wifi = wm
        if (wifi == null) {
            onNote("WiFi tidak tersedia di perangkat ini.")
            return false
        }
        if (!wifi.isWifiEnabled) {
            onNote("WiFi mati. Nyalakan WiFi dulu untuk melacak arah sinyalnya.")
            return false
        }
        running = true
        clearSamples()
        registerSensors()
        registerScan()
        registerLocation()
        refreshAps()
        handler.post(tick)
        emit()
        return true
    }

    fun stop() {
        running = false
        handler.removeCallbacksAndMessages(null)
        try { sm?.unregisterListener(sensorListener) } catch (_: Exception) {}
        try { app.unregisterReceiver(scanReceiver) } catch (_: Exception) {}
        try { lm?.removeUpdates(locListener) } catch (_: Exception) {}
    }

    fun setMode(m: Mode) {
        if (mode == m) return
        mode = m
        clearSamples()
        emit()
    }

    /** Hapus sampel dan hasil (mulai sapuan/jalan baru). */
    fun reset() {
        clearSamples()
        emit()
    }

    /** Ganti target ke AP berikutnya (urut dari yang terkuat). */
    fun nextTarget() {
        if (aps.isEmpty()) return
        val i = aps.indexOfFirst { it.bssid == targetBssid }
        targetBssid = aps[(i + 1) % aps.size].bssid
        userPicked = true
        clearSamples()
        emit()
    }

    private fun clearSamples() {
        sweepSamples.clear()
        walkSamples.clear()
        sweepResult = null
        source = null
        sourceNote = null
    }

    // ---- Sensor arah ----

    private val rot = FloatArray(9)
    private val remapped = FloatArray(9)
    private val ori = FloatArray(3)

    private val sensorListener = object : SensorEventListener {
        override fun onSensorChanged(e: SensorEvent) {
            if (e.sensor.type != Sensor.TYPE_ROTATION_VECTOR) return
            SensorManager.getRotationMatrixFromVector(rot, e.values)
            // rot[8] = komponen vertikal sumbu Z HP: dekat ±1 berarti HP rata, dekat 0 berarti tegak.
            val flat = kotlin.math.abs(rot[8]) > 0.7f
            val m = if (flat) rot else {
                SensorManager.remapCoordinateSystem(rot, SensorManager.AXIS_X, SensorManager.AXIS_Z, remapped)
                remapped
            }
            SensorManager.getOrientation(m, ori)
            var az = Math.toDegrees(ori[0].toDouble())
            az += displayRotationDeg()
            headingRaw = EmeDirection.norm360(az)
            sensorOk = true
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    }

    /** Koreksi bila layar diputar (landscape). Tegak biasa = 0. */
    @Suppress("DEPRECATION")
    private fun displayRotationDeg(): Double {
        val wmgr = app.getSystemService(Context.WINDOW_SERVICE) as? WindowManager ?: return 0.0
        return when (wmgr.defaultDisplay.rotation) {
            Surface.ROTATION_90 -> 90.0
            Surface.ROTATION_180 -> 180.0
            Surface.ROTATION_270 -> 270.0
            else -> 0.0
        }
    }

    private fun registerSensors() {
        val s = sm?.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        if (s == null) {
            onNote("HP ini tidak punya sensor kompas (rotation vector). Arah tidak bisa dibaca.")
            return
        }
        sm?.registerListener(sensorListener, s, SensorManager.SENSOR_DELAY_GAME, handler)
    }

    // ---- WiFi ----

    private val scanReceiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context?, i: Intent?) {
            scanSeenAt = System.currentTimeMillis()
            refreshAps()
            recordScanSampleIfOtherTarget()
        }
    }

    private fun registerScan() {
        val f = IntentFilter(WifiManager.SCAN_RESULTS_AVAILABLE_ACTION)
        if (Build.VERSION.SDK_INT >= 33) {
            app.registerReceiver(scanReceiver, f, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            app.registerReceiver(scanReceiver, f)
        }
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    private fun connectedInfo(): Ap? {
        val info = try { wm?.connectionInfo } catch (_: Exception) { null } ?: return null
        val bssid = info.bssid ?: return null
        if (bssid == "02:00:00:00:00:00" || info.rssi <= -127) return null
        val ssid = (info.ssid ?: "").trim('"').let { if (it == "<unknown ssid>") "" else it }
        return Ap(ssid, bssid, info.rssi, info.frequency, true)
    }

    @SuppressLint("MissingPermission")
    private fun refreshAps() {
        val conn = connectedInfo()
        val list = ArrayList<Ap>()
        conn?.let { list.add(it) }
        val results: List<ScanResult> = try { wm?.scanResults ?: emptyList() } catch (_: Exception) { emptyList() }
        for (r in results) {
            val bssid = r.BSSID ?: continue
            if (conn != null && bssid.equals(conn.bssid, ignoreCase = true)) continue
            @Suppress("DEPRECATION")
            val ssid = if (Build.VERSION.SDK_INT >= 33) (r.wifiSsid?.toString() ?: "").trim('"') else (r.SSID ?: "")
            list.add(Ap(ssid, bssid, r.level, r.frequency, false))
        }
        aps = list.sortedWith(compareByDescending<Ap> { it.connected }.thenByDescending { it.rssi })
        if (aps.none { it.bssid == targetBssid } || (!userPicked && conn != null && targetBssid != conn.bssid)) {
            if (targetBssid != null && aps.none { it.bssid == targetBssid } && userPicked) userPicked = false
            val next = aps.firstOrNull()
            if (next?.bssid != targetBssid) {
                targetBssid = next?.bssid
                clearSamples()
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun requestScanIfDue() {
        val now = System.currentTimeMillis()
        if (now - lastScanReqAt < SCAN_EVERY_MS) return
        lastScanReqAt = now
        @Suppress("DEPRECATION")
        val ok = try { wm?.startScan() ?: false } catch (_: Exception) { false }
        if (!ok && !noScanNoted && target?.connected != true) {
            noScanNoted = true
            onNote("Android membatasi pemindaian WiFi. AP yang tidak tersambung diperbarui lebih lambat; sambungkan ke AP yang dilacak untuk pembacaan cepat.")
        }
    }

    // ---- Lokasi ----

    private val locListener = object : LocationListener {
        override fun onLocationChanged(l: Location) {
            val mock = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) l.isMock else {
                @Suppress("DEPRECATION") l.isFromMockProvider
            }
            if (mock) {
                if (!mockNoted) { mockNoted = true; onNote("Lokasi tiruan aktif; posisi tiruan tidak dipakai untuk melacak sumber.") }
                return
            }
            if (l.hasAccuracy() && l.accuracy > MAX_ACCURACY_M) return
            myLat = l.latitude
            myLon = l.longitude
            if (!haveDeclination) {
                try {
                    declination = GeomagneticField(l.latitude.toFloat(), l.longitude.toFloat(), l.altitude.toFloat(), System.currentTimeMillis())
                        .declination.toDouble()
                    haveDeclination = true
                } catch (_: Exception) {
                }
            }
            if (mode == Mode.WALK) addWalkSample(l.latitude, l.longitude)
        }

        @Deprecated("Deprecated in Android")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        override fun onProviderEnabled(provider: String) {}
        override fun onProviderDisabled(provider: String) {}
    }

    @SuppressLint("MissingPermission")
    private fun registerLocation() {
        val mgr = lm ?: return
        val provider = when {
            mgr.isProviderEnabled(LocationManager.GPS_PROVIDER) -> LocationManager.GPS_PROVIDER
            mgr.isProviderEnabled(LocationManager.NETWORK_PROVIDER) -> LocationManager.NETWORK_PROVIDER
            else -> {
                onNote("Lokasi mati. Mode Putar tetap jalan; mode Jalan dan titik posisi butuh GPS.")
                return
            }
        }
        try {
            mgr.requestLocationUpdates(provider, 1_000L, 0f, locListener, Looper.getMainLooper())
        } catch (_: Exception) {
        }
    }

    // ---- Pengumpulan sampel ----

    private val tick = object : Runnable {
        override fun run() {
            if (!running) return
            heading = headingRaw?.let { EmeDirection.smoothAngle(heading, it, 0.35) } ?: heading
            requestScanIfDue()
            val t = target
            if (t != null && t.connected) {
                // AP tersambung: pembacaan langsung, tanpa menunggu pemindaian.
                val c = connectedInfo()
                if (c != null && c.bssid == t.bssid) {
                    aps = aps.map { if (it.bssid == c.bssid) c else it }
                    addSample(c.rssi)
                }
            }
            recompute()
            emit()
            handler.postDelayed(this, RSSI_POLL_MS)
        }
    }

    private fun recordScanSampleIfOtherTarget() {
        val t = target ?: return
        if (t.connected) return
        addSample(t.rssi)
    }

    private fun addSample(rssi: Int) {
        val h = heading ?: return
        val now = System.currentTimeMillis()
        sweepSamples.add(EmeDirection.Sample(rssi, trueHeading(h), atMs = now))
        val cutoff = now - SWEEP_WINDOW_MS
        while (sweepSamples.isNotEmpty() && sweepSamples[0].atMs < cutoff) sweepSamples.removeAt(0)
    }

    private fun addWalkSample(lat: Double, lon: Double) {
        val t = target ?: return
        val h = heading ?: 0.0
        walkSamples.add(EmeDirection.Sample(t.rssi, trueHeading(h), lat, lon, System.currentTimeMillis()))
        while (walkSamples.size > EmeDirection.MAX_WALK_SAMPLES) walkSamples.removeAt(0)
    }

    private fun trueHeading(h: Double) = EmeDirection.norm360(h + if (haveDeclination) declination else 0.0)

    private fun recompute() {
        if (mode == Mode.SWEEP) {
            sweepResult = EmeDirection.sweep(sweepSamples)
        } else {
            val now = System.currentTimeMillis()
            if (now - lastLocateAt >= LOCATE_EVERY_MS) {
                lastLocateAt = now
                val s = EmeDirection.locate(walkSamples)
                source = s
                sourceNote = if (s == null) EmeDirection.whyNot(walkSamples) else s.note
            }
        }
    }

    private fun emit() {
        val h = heading?.let { trueHeading(it) }
        onState(
            State(
                mode = mode,
                headingDeg = h,
                trueNorth = haveDeclination,
                target = target,
                aps = aps,
                sweep = sweepResult,
                source = source,
                sourceNote = sourceNote,
                myLat = myLat,
                myLon = myLon,
                sampleCount = if (mode == Mode.SWEEP) sweepSamples.size else walkSamples.size,
                sensorOk = sensorOk,
            )
        )
    }

    private companion object {
        const val RSSI_POLL_MS = 400L
        const val SCAN_EVERY_MS = 6_000L
        const val SWEEP_WINDOW_MS = 25_000L
        const val LOCATE_EVERY_MS = 1_500L
        const val MAX_ACCURACY_M = 25f
    }
}
