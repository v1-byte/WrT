package com.frostbyte.wrt.location

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import com.frostbyte.wrt.MainActivity

/**
 * Foreground service that publishes mock GPS via test provider.
 * Device must allow mock locations / select this app as mock location app in Developer options.
 */
class MockLocationService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var locationManager: LocationManager? = null
    private var lat = 0.0
    private var lng = 0.0
    private var acc = 10f
    private var running = false

    // Pergeseran acak (meter) yang kembali ke titik: GPS asli tidak pernah
    // memberi koordinat identik di tiap pembacaan.
    private val rnd = java.util.Random()
    private var dxM = 0.0
    private var dyM = 0.0

    private fun providers(): List<String> {
        val l = mutableListOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) l.add(LocationManager.FUSED_PROVIDER)
        return l
    }

    private fun makeLocation(provider: String, la: Double, ln: Double, a: Float): Location =
        Location(provider).apply {
            latitude = la
            longitude = ln
            accuracy = a
            speed = 0f
            time = System.currentTimeMillis()
            elapsedRealtimeNanos = SystemClock.elapsedRealtimeNanos()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                bearingAccuracyDegrees = 1f
                speedAccuracyMetersPerSecond = 0.1f
                verticalAccuracyMeters = 3f
            }
        }

    private val tick = object : Runnable {
        override fun run() {
            if (!running) return
            try {
                val sigma = maxOf(0.6, acc * 0.10)
                val limit = maxOf(2.0, acc * 0.6)
                dxM = (dxM * 0.85 + rnd.nextGaussian() * sigma).coerceIn(-limit, limit)
                dyM = (dyM * 0.85 + rnd.nextGaussian() * sigma).coerceIn(-limit, limit)
                val la = (lat + dyM / 111320.0).coerceIn(-90.0, 90.0)
                val ln = lng + dxM / (111320.0 * maxOf(0.01, Math.cos(Math.toRadians(lat))))
                val a = (acc * (0.85 + rnd.nextDouble() * 0.3)).toFloat().coerceAtLeast(1f)
                for (p in providers()) {
                    try {
                        locationManager?.setTestProviderLocation(p, makeLocation(p, la, ln, a))
                    } catch (e: Exception) {
                        // GPS wajib berhasil; provider lain boleh gagal.
                        if (p == LocationManager.GPS_PROVIDER) throw e
                    }
                }
                MockLocationState.setActive(this@MockLocationService, true, lat, lng, "Mock location aktif", acc)
                handler.postDelayed(this, INTERVAL_MS)
            } catch (e: Exception) {
                MockLocationState.setActive(
                    this@MockLocationService, false, lat, lng,
                    "Gagal update: ${e.message}"
                )
                stopSelf()
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (intent == null) {
            // Dimulai ulang oleh sistem tanpa intent: pakai koordinat terakhir, jangan jatuh ke 0,0.
            val last = MockLocationState.snapshot(this)
            val la = last["lat"] as? Double
            val ln = last["lng"] as? Double
            if (last["active"] != true || la == null || ln == null) {
                stopSelf()
                return START_NOT_STICKY
            }
            lat = la
            lng = ln
        } else {
            lat = intent.getDoubleExtra(EXTRA_LAT, 0.0)
            lng = intent.getDoubleExtra(EXTRA_LNG, 0.0)
            acc = intent.getFloatExtra(EXTRA_ACC, 10f).coerceIn(1f, 5000f)
            dxM = 0.0
            dyM = 0.0
        }

        startForeground(NOTIF_ID, buildNotification("Aktif di ${"%.5f".format(lat)}, ${"%.5f".format(lng)}"))
        try {
            setupProvider()
            running = true
            handler.removeCallbacks(tick)
            handler.post(tick)
            MockLocationState.setActive(this, true, lat, lng, "Mock location aktif", acc)
        } catch (e: SecurityException) {
            MockLocationState.setActive(this, false, lat, lng,
                "Izin ditolak. Pilih WRT sebagai app mock location di Opsi pengembang.")
            stopSelf()
        } catch (e: Exception) {
            MockLocationState.setActive(this, false, lat, lng, "Error: ${e.message}")
            stopSelf()
        }
        return START_STICKY
    }

    private fun setupProvider() {
        val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        locationManager = lm
        fun ensure(name: String) {
            try {
                lm.addTestProvider(
                    name, false, false, false, false,
                    true, true, true,
                    1, // POWER_USAGE_LOW
                    1  // ACCURACY_FINE
                )
            } catch (_: IllegalArgumentException) {
                // already exists
            } catch (_: Exception) {
                try {
                    @Suppress("DEPRECATION")
                    lm.addTestProvider(name, false, false, false, false, true, true, true, 1, 1)
                } catch (_: Exception) {}
            }
            try {
                lm.setTestProviderEnabled(name, true)
            } catch (_: Exception) {}
        }
        ensure(LocationManager.GPS_PROVIDER)
        for (p in providers().drop(1)) {
            try { ensure(p) } catch (_: Exception) {}
        }
    }

    private fun buildNotification(text: String): Notification {
        val channelId = "wrt_mock_location"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(
                NotificationChannel(channelId, "Mock Location", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val stop = PendingIntent.getService(
            this, 1,
            Intent(this, MockLocationService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return NotificationCompat.Builder(this, channelId)
            .setContentTitle("WRT Mock Location")
            .setContentText(text)
            .setSmallIcon(com.frostbyte.wrt.R.drawable.ic_stat_wrt)
            .setContentIntent(open)
            .addAction(0, "Stop", stop)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .build()
    }

    override fun onDestroy() {
        running = false
        handler.removeCallbacks(tick)
        // Hapus test provider agar lokasi asli perangkat kembali setelah Stop.
        for (p in providers()) {
            try { locationManager?.setTestProviderEnabled(p, false) } catch (_: Exception) {}
            try { locationManager?.removeTestProvider(p) } catch (_: Exception) {}
        }
        MockLocationState.setActive(this, false, lat, lng, "Mock location dimatikan")
        super.onDestroy()
    }

    companion object {
        const val ACTION_STOP = "com.frostbyte.wrt.STOP_MOCK"
        const val EXTRA_LAT = "lat"
        const val EXTRA_LNG = "lng"
        const val EXTRA_ACC = "acc"
        private const val NOTIF_ID = 4201
        private const val INTERVAL_MS = 1000L
    }
}

object MockLocationState {
    private const val PREF = "wrt_mock_loc"
    private const val K_ACTIVE = "active"
    private const val K_LAT = "lat"
    private const val K_LNG = "lng"
    private const val K_STATUS = "status"
    private const val K_ACC = "acc"

    fun setActive(
        ctx: Context, active: Boolean, lat: Double, lng: Double, status: String,
        acc: Float? = null
    ) {
        val ed = ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE).edit()
            .putBoolean(K_ACTIVE, active)
            .putString(K_STATUS, status)
        // Koordinat (0,0) berarti "belum pernah diisi": jangan timpa titik terakhir yang valid.
        if (!(lat == 0.0 && lng == 0.0)) {
            ed.putString(K_LAT, lat.toString()).putString(K_LNG, lng.toString())
        }
        if (acc != null) ed.putString(K_ACC, acc.toString())
        ed.apply()
        MockTileService.refresh(ctx)
    }

    /** Titik terakhir yang valid (untuk Quick Settings Tile), atau null. */
    fun lastPoint(ctx: Context): Triple<Double, Double, Float>? {
        val p = ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE)
        val la = p.getString(K_LAT, null)?.toDoubleOrNull() ?: return null
        val ln = p.getString(K_LNG, null)?.toDoubleOrNull() ?: return null
        val a = p.getString(K_ACC, null)?.toFloatOrNull() ?: 10f
        return Triple(la, ln, a)
    }

    /** True bila WRT dipilih di Opsi pengembang > Pilih aplikasi lokasi tiruan. */
    fun isMockApp(ctx: Context): Boolean = try {
        val ops = ctx.getSystemService(Context.APP_OPS_SERVICE) as android.app.AppOpsManager
        val uid = android.os.Process.myUid()
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ops.unsafeCheckOpNoThrow("android:mock_location", uid, ctx.packageName)
        } else {
            @Suppress("DEPRECATION")
            ops.checkOpNoThrow("android:mock_location", uid, ctx.packageName)
        }
        mode == android.app.AppOpsManager.MODE_ALLOWED
    } catch (e: Exception) {
        false
    }

    fun snapshot(ctx: Context): Map<String, Any?> {
        val p = ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE)
        return mapOf(
            "appSelected" to isMockApp(ctx),
            "active" to p.getBoolean(K_ACTIVE, false),
            "lat" to (p.getString(K_LAT, null)?.toDoubleOrNull()),
            "lng" to (p.getString(K_LNG, null)?.toDoubleOrNull()),
            "acc" to (p.getString(K_ACC, null)?.toDoubleOrNull()),
            "status" to p.getString(K_STATUS, "Belum aktif")
        )
    }
}
