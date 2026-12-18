package com.frostbyte.wrt.overlay

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.telephony.CellIdentityNr
import android.telephony.CellInfo
import android.telephony.CellInfoLte
import android.telephony.CellInfoNr
import android.telephony.CellInfoWcdma
import android.telephony.CellSignalStrengthNr
import android.telephony.TelephonyManager
import androidx.annotation.RequiresApi
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * Mengukur sinyal nyata untuk peta EME: posisi dari GPS HP dan kekuatan sel dari modem.
 *
 * Tanpa Google Play Services (WRT adalah alat privasi): hanya [LocationManager] dan [TelephonyManager].
 * Tidak ada data yang keluar dari HP; hasilnya hanya dikirim ke peta lokal lewat [onRecords].
 *
 * Titik dari lokasi tiruan dibuang di [LiveRfRows]; di sini pengguna hanya diberi tahu sekali.
 * Aturan pemilihan titik ada di [LiveRfRows] supaya bisa diuji tanpa perangkat.
 *
 * Ketahanan: posisi basi, terlalu akurat-buruk, atau diambil saat melaju kencang ditolak dan dihitung ([LiveRfRows.Stats]);
 * bila 45 detik berlalu tanpa titik, alasannya dijelaskan sekali lewat [onNote], dan ringkasan sesi dikirim lewat [onStats].
 *
 * Akurasi: tiap titik adalah median dari [SAMPLE_COUNT] pembacaan modem berturut-turut (selang [SAMPLE_GAP_MS] ms).
 * Di Android 10+ pembacaan diminta baru lewat `requestCellInfoUpdate`; `getAllCellInfo` bisa mengembalikan cache,
 * jadi pembacaan yang lebih tua dari 5 detik dibuang. Posisi diambil sekali di awal; sekitar satu detik
 * pengumpulan, HP yang sedang bergerak cepat bisa bergeser beberapa meter dari titik itu.
 *
 * Belum dicoba di HP: sandbox pembuatan kode ini tidak punya Android SDK.
 */
internal class LiveRfSampler(
    ctx: Context,
    private val onRecords: (String) -> Unit,
    private val onNote: (String) -> Unit,
    /** Ringkasan satu baris untuk kontrol peta; dipanggil tiap ada perubahan hitungan. */
    private val onStats: (String) -> Unit = {},
) {
    private val app = ctx.applicationContext
    private val lm = app.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
    private val tm = app.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager

    private var running = false
    private var lastFix: LiveRfRows.Fix? = null
    private var lastKey: String? = null
    private var seq = 0L
    private var mockNoted = false
    private var collecting = false
    private var startedAtMs = 0L
    private var gotPosition = false
    private var stallNoted = false
    private val stats = LiveRfRows.Stats()
    private val handler = Handler(Looper.getMainLooper())

    val isRunning: Boolean get() = running

    private val listener = object : LocationListener {
        override fun onLocationChanged(location: Location) = handle(location)

        @Deprecated("Deprecated in Android")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        override fun onProviderEnabled(provider: String) {}
        override fun onProviderDisabled(provider: String) {}
    }

    /** True bila pembaruan lokasi berhasil didaftarkan. Alasan gagal dikirim lewat [onNote]. */
    @SuppressLint("MissingPermission")
    fun start(): Boolean {
        if (running) return true
        if (app.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            onNote("Izin lokasi presisi belum diberikan.")
            return false
        }
        val mgr = lm ?: run {
            onNote("Layanan lokasi tidak tersedia di perangkat ini.")
            return false
        }
        // GPS diutamakan: posisi dari jaringan diturunkan dari sel/Wi-Fi, jadi kurang pantas untuk memetakan sinyal.
        val provider = when {
            mgr.isProviderEnabled(LocationManager.GPS_PROVIDER) -> LocationManager.GPS_PROVIDER
            mgr.isProviderEnabled(LocationManager.NETWORK_PROVIDER) -> LocationManager.NETWORK_PROVIDER
            else -> {
                onNote("Lokasi mati. Nyalakan GPS lalu ketuk Mulai ukur lagi.")
                return false
            }
        }
        return try {
            mgr.requestLocationUpdates(provider, 5_000L, 10f, listener, Looper.getMainLooper())
            running = true
            startedAtMs = System.currentTimeMillis()
            gotPosition = false
            stallNoted = false
            stats.reset()
            onStats(LiveRfRows.summaryLine(stats))
            scheduleStallCheck()
            true
        } catch (e: SecurityException) {
            onNote("Izin lokasi ditolak sistem.")
            false
        } catch (e: Exception) {
            onNote("Pengukuran tidak bisa dimulai: ${e.javaClass.simpleName}")
            false
        }
    }

    fun stop() {
        try {
            lm?.removeUpdates(listener)
        } catch (_: Exception) {
        }
        running = false
        handler.removeCallbacksAndMessages(null)
        collecting = false
        lastFix = null
        lastKey = null
        mockNoted = false
        stallNoted = false
    }

    /** Cek berkala: bila lama tanpa titik, jelaskan sebabnya sekali (lihat [LiveRfRows.stallHint]). */
    private fun scheduleStallCheck() {
        handler.postDelayed({
            if (!running) return@postDelayed
            val hint = LiveRfRows.stallHint(System.currentTimeMillis() - startedAtMs, stats, gotPosition)
            if (hint != null && !stallNoted) {
                stallNoted = true
                onNote(hint)
            }
            if (stats.accepted == 0) scheduleStallCheck()
        }, STALL_CHECK_MS)
    }

    private fun handle(loc: Location) {
        val mock = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            loc.isMock
        } else {
            @Suppress("DEPRECATION") loc.isFromMockProvider
        }
        if (mock) {
            gotPosition = true
            stats.reject(LiveRfRows.Reject.MOCK)
            onStats(LiveRfRows.summaryLine(stats))
            if (!mockNoted) {
                mockNoted = true
                onNote("Lokasi tiruan sedang aktif. Titik tiruan tidak dicatat sebagai data nyata.")
            }
            return
        }
        gotPosition = true
        val now = System.currentTimeMillis()
        val fix = LiveRfRows.Fix(
            lat = loc.latitude,
            lon = loc.longitude,
            accuracyM = if (loc.hasAccuracy()) loc.accuracy else null,
            mock = false,
            atMs = now,
            speedMps = if (loc.hasSpeed()) loc.speed else null,
            ageMs = fixAgeMs(loc),
        )
        val why = LiveRfRows.rejectReason(fix)
        if (why != null) {
            stats.reject(why)
            onStats(LiveRfRows.summaryLine(stats))
            return
        }
        if (collecting) return
        // Pembacaan cepat (boleh cache) hanya untuk memutuskan perlu mengumpulkan atau tidak.
        val key = LiveRfRows.cellKey(readCells())
        if (!LiveRfRows.shouldPush(lastFix, lastKey, fix, key)) return
        collect(fix)
    }

    /** Kumpulkan [SAMPLE_COUNT] pembacaan sel segar, ambil mediannya, lalu kirim satu titik. */
    private fun collect(fix: LiveRfRows.Fix) {
        collecting = true
        val readouts = ArrayList<List<LiveRfRows.Cell>>()
        fun step(i: Int) {
            if (!running) {
                collecting = false
                return
            }
            requestFresh { cells ->
                readouts.add(cells)
                if (i + 1 < SAMPLE_COUNT) {
                    handler.postDelayed({ step(i + 1) }, SAMPLE_GAP_MS)
                } else {
                    finish(fix, readouts)
                }
            }
        }
        step(0)
    }

    private fun finish(fix: LiveRfRows.Fix, readouts: List<List<LiveRfRows.Cell>>) {
        collecting = false
        if (!running) return
        val cells = LiveRfRows.aggregate(readouts)
        val records = LiveRfRows.toRecords(fix, cells, iso(fix.atMs), seq++)
        if (records.isEmpty()) return
        lastFix = fix
        lastKey = LiveRfRows.cellKey(cells)
        stats.accept(records)
        onStats(LiveRfRows.summaryLine(stats))
        onRecords(LiveRfRows.toJsonArray(records))
    }

    /**
     * Satu pembacaan sel yang segar. Android 10+: `requestCellInfoUpdate` (dengan batas waktu, karena sebagian
     * HP tidak pernah memanggil balik). Sebelumnya: `getAllCellInfo`, yang tetap disaring umurnya.
     */
    @SuppressLint("MissingPermission", "NewApi")
    private fun requestFresh(onDone: (List<LiveRfRows.Cell>) -> Unit) {
        val t = tm
        if (t == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            onDone(readCells())
            return
        }
        var answered = false
        val answer: (List<LiveRfRows.Cell>) -> Unit = { cells ->
            if (!answered) {
                answered = true
                onDone(cells)
            }
        }
        handler.postDelayed({ answer(readCells()) }, FRESH_TIMEOUT_MS)
        try {
            requestUpdateApi29(t) { infos -> answer(mapAll(infos)) }
        } catch (_: Exception) {
            answer(readCells())
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    @SuppressLint("MissingPermission")
    private fun requestUpdateApi29(t: TelephonyManager, onInfos: (List<CellInfo>) -> Unit) {
        t.requestCellInfoUpdate(
            app.mainExecutor,
            object : TelephonyManager.CellInfoCallback() {
                override fun onCellInfo(cellInfo: MutableList<CellInfo>) = onInfos(cellInfo)
                override fun onError(errorCode: Int, detail: Throwable?) = onInfos(emptyList())
            },
        )
    }

    /** Umur posisi (ms) dari cap waktu sistem; null bila tidak masuk akal. */
    private fun fixAgeMs(loc: Location): Long? {
        val t = loc.elapsedRealtimeNanos / 1_000_000L
        if (t <= 0L) return null
        val age = SystemClock.elapsedRealtime() - t
        return if (age < 0) null else age
    }

    private fun iso(ms: Long): String =
        SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US)
            .apply { timeZone = TimeZone.getTimeZone("UTC") }
            .format(Date(ms))

    @SuppressLint("MissingPermission")
    private fun readCells(): List<LiveRfRows.Cell> {
        val infos: List<CellInfo> = (try {
            tm?.allCellInfo
        } catch (_: Exception) {
            null
        }) ?: return emptyList()
        return mapAll(infos)
    }

    /** Petakan dan buang pembacaan basi (umur lebih dari 5 detik). */
    private fun mapAll(infos: List<CellInfo>): List<LiveRfRows.Cell> {
        val out = ArrayList<LiveRfRows.Cell>()
        for (ci in infos) {
            try {
                if (!LiveRfRows.isFresh(ageMs(ci))) continue
                map(ci)?.let { out.add(it) }
            } catch (_: Exception) {
            }
        }
        return out
    }

    /** Umur pembacaan (ms) dari cap waktu modem; null bila tidak diketahui. */
    @SuppressLint("NewApi")
    @Suppress("DEPRECATION")
    private fun ageMs(ci: CellInfo): Long? {
        val ts = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) ci.timestampMillis else ci.timeStamp / 1_000_000L
        if (ts <= 0L) return null
        val age = SystemClock.elapsedRealtime() - ts
        return if (age < 0) null else age
    }

    // Versi dicek lewat variabel lokal (v26/v28/v29); lint tidak mengenalinya sebagai pelindung API.
    @SuppressLint("NewApi")
    private fun map(ci: CellInfo): LiveRfRows.Cell? {
        val v26 = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
        val v28 = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
        val v29 = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
        return when {
            ci is CellInfoLte -> {
                val id = ci.cellIdentity
                val s = ci.cellSignalStrength
                LiveRfRows.Cell(
                    tech = "4G",
                    registered = ci.isRegistered,
                    cellId = idString(id.ci),
                    mccMnc = if (v28) mccMnc(id.mccString, id.mncString) else null,
                    rsrp = if (v26) avail(s.rsrp) else null,
                    rsrq = if (v26) avail(s.rsrq) else null,
                    sinr = if (v26) avail(s.rssnr) else null,
                    rssi = avail(s.dbm),
                )
            }
            ci is CellInfoWcdma -> {
                val id = ci.cellIdentity
                val s = ci.cellSignalStrength
                LiveRfRows.Cell(
                    tech = "3G",
                    registered = ci.isRegistered,
                    cellId = idString(id.cid),
                    mccMnc = if (v28) mccMnc(id.mccString, id.mncString) else null,
                    // Sebelum Android 10 hanya ada dbm, yang untuk WCDMA diturunkan dari RSCP.
                    rscp = if (v29) avail(s.rscp) else avail(s.dbm),
                    ecNo = if (v29) avail(s.ecNo) else null,
                )
            }
            v29 -> mapNr(ci)
            else -> null // GSM/2G dan CDMA tidak dikenal RF Atlas.
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun mapNr(ci: CellInfo): LiveRfRows.Cell? {
        val nr = ci as? CellInfoNr ?: return null
        val id = nr.cellIdentity as? CellIdentityNr ?: return null
        val s = nr.cellSignalStrength as? CellSignalStrengthNr ?: return null
        return LiveRfRows.Cell(
            tech = "5G",
            registered = nr.isRegistered,
            cellId = id.nci.takeIf { it != Long.MAX_VALUE && it >= 0 }?.toString(),
            mccMnc = mccMnc(id.mccString, id.mncString),
            rsrp = avail(s.ssRsrp),
            rsrq = avail(s.ssRsrq),
            sinr = avail(s.ssSinr),
        )
    }

    /** Android memakai Int.MAX_VALUE untuk "tidak tersedia". */
    private fun avail(v: Int): Int? = if (v == Int.MAX_VALUE) null else v

    private fun idString(v: Int): String? = if (v == Int.MAX_VALUE || v < 0) null else v.toString()

    private fun mccMnc(mcc: String?, mnc: String?): String? =
        if (mcc.isNullOrBlank() || mnc.isNullOrBlank()) null else "$mcc-$mnc"

    private companion object {
        const val SAMPLE_COUNT = 4
        const val SAMPLE_GAP_MS = 300L
        const val FRESH_TIMEOUT_MS = 1_500L
        const val STALL_CHECK_MS = 15_000L
    }
}
