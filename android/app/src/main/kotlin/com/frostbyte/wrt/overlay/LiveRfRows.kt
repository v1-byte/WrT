package com.frostbyte.wrt.overlay

import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Titik ukur nyata untuk peta EME (RF Atlas). Bagian ini murni (hanya org.json) supaya aturannya bisa
 * diuji lewat JVM; pembacaan GPS dan modem ada di [LiveRfSampler].
 *
 * Aturan:
 *  - titik dari lokasi tiruan (mock) tidak pernah dicatat sebagai data nyata;
 *  - titik dengan akurasi buruk (lebih dari 30 m) dibuang, karena menaruh sinyal di tempat yang salah lebih buruk daripada kosong;
 *  - pembacaan sel yang basi (lebih dari 5 detik) dibuang, dan satu titik adalah MEDIAN beberapa pembacaan
 *    berturut-turut, supaya lonjakan sesaat tidak masuk;
 *  - hanya sel yang sedang melayani (registered) 3G/4G/5G yang dicatat; 2G tidak dikenal RF Atlas;
 *  - nilai "tidak tersedia" dari Android (Int.MAX_VALUE) dan nilai di luar rentang wajar dibuang, tidak ditebak;
 *  - titik dikirim hanya bila HP sudah berpindah, selnya berganti, atau sudah cukup lama;
 *  - posisi yang basi (lebih dari 10 detik) atau diambil saat HP melaju kencang (lebih dari 20 m/s, sekitar 72 km/jam)
 *    dibuang, karena posisi diambil sekali di awal pengumpulan dan bisa bergeser puluhan meter dari tempat sinyal terbaca;
 *  - tiap penolakan dihitung per alasan ([Stats]) supaya pengguna tahu mengapa titik tidak muncul ([stallHint]).
 */
internal object LiveRfRows {
    /** Awalan id semua titik nyata; dipakai skrip peta untuk membedakannya dari data lain. */
    const val ID_PREFIX = "live-"

    /** Akurasi horizontal terburuk yang masih diterima (meter). */
    const val MAX_ACCURACY_M = 30f

    /** Pembacaan sel yang lebih tua dari ini dianggap basi (cache modem) dan dibuang. */
    const val MAX_CELL_AGE_MS = 5_000L

    const val MIN_INTERVAL_MS = 8_000L
    const val MAX_INTERVAL_MS = 30_000L
    const val MIN_MOVE_M = 20.0

    /** Posisi yang lebih tua dari ini dianggap basi (cache GPS) dan dibuang. */
    const val MAX_FIX_AGE_MS = 10_000L

    /** Kecepatan tertinggi yang masih diterima (m/s). Di atasnya posisi bergeser terlalu jauh selama pengumpulan. */
    const val MAX_SPEED_MPS = 20f

    /** Berapa lama pengukuran boleh berjalan tanpa satu titik pun sebelum alasannya dijelaskan ke pengguna. */
    const val STALL_AFTER_MS = 45_000L

    /** Alasan sebuah posisi tidak dipakai. */
    enum class Reject { INVALID, MOCK, ACCURACY, STALE, SPEED }

    data class Fix(
        val lat: Double,
        val lon: Double,
        val accuracyM: Float?,
        val mock: Boolean,
        val atMs: Long,
        /** Kecepatan dari GPS (m/s); null bila tidak dilaporkan. */
        val speedMps: Float? = null,
        /** Umur posisi saat diterima (ms); null bila tidak diketahui. */
        val ageMs: Long? = null,
    )

    /** [tech] salah satu "3G", "4G", "5G". Nilai null berarti modem tidak melaporkannya. */
    data class Cell(
        val tech: String,
        val registered: Boolean,
        val cellId: String?,
        val mccMnc: String?,
        val rsrp: Int? = null,
        val rsrq: Int? = null,
        val sinr: Int? = null,
        val rscp: Int? = null,
        val rssi: Int? = null,
        val ecNo: Int? = null,
        /** Berapa pembacaan yang digabung menjadi sel ini (1 = tanpa median). */
        val samples: Int = 1,
        /** Selisih terbesar-terkecil kuat sinyal utama antar pembacaan (dB); petunjuk kestabilan. */
        val spreadDb: Int? = null,
    )

    /** Null bila posisi layak dipakai; selain itu alasan pertama yang gagal. */
    fun rejectReason(fix: Fix): Reject? = when {
        fix.mock -> Reject.MOCK
        fix.lat !in -90.0..90.0 || fix.lon !in -180.0..180.0 || (fix.lat == 0.0 && fix.lon == 0.0) -> Reject.INVALID
        fix.accuracyM != null && fix.accuracyM > MAX_ACCURACY_M -> Reject.ACCURACY
        fix.ageMs != null && fix.ageMs > MAX_FIX_AGE_MS -> Reject.STALE
        fix.speedMps != null && fix.speedMps > MAX_SPEED_MPS -> Reject.SPEED
        else -> null
    }

    fun fixUsable(fix: Fix): Boolean = rejectReason(fix) == null

    /** Hitungan sesi pengukuran: titik yang masuk, posisi yang ditolak per alasan, dan titik terakhir. */
    class Stats {
        var accepted = 0
            private set
        var lastTech: String? = null
            private set
        var lastDbm: Int? = null
            private set
        var lastCellId: String? = null
            private set
        private val rejected = HashMap<Reject, Int>()

        fun reject(r: Reject) {
            rejected[r] = (rejected[r] ?: 0) + 1
        }

        fun rejectedCount(r: Reject): Int = rejected[r] ?: 0
        fun totalRejected(): Int = rejected.values.sum()

        /** Catat titik yang berhasil dikirim; [records] adalah hasil [toRecords]. */
        fun accept(records: List<JSONObject>) {
            if (records.isEmpty()) return
            accepted += records.size
            val last = records.last()
            lastTech = last.optString("networkTechnology").ifEmpty { null }
            lastDbm = if (last.has("rssiDbm")) last.optInt("rssiDbm") else null
            lastCellId = last.optString("servingCellId").ifEmpty { null }
        }

        fun reset() {
            accepted = 0
            lastTech = null
            lastDbm = null
            lastCellId = null
            rejected.clear()
        }
    }

    /** Satu baris ringkas untuk kontrol peta, mis. "12 titik · 4G −95 dBm · sel 12345678". */
    fun summaryLine(st: Stats): String {
        if (st.accepted == 0) {
            val rej = st.totalRejected()
            return if (rej == 0) "Menunggu GPS dan sinyal sel…" else "0 titik · $rej posisi ditolak"
        }
        val parts = ArrayList<String>()
        parts.add("${st.accepted} titik")
        val tech = st.lastTech
        val dbm = st.lastDbm
        if (tech != null && dbm != null) parts.add("$tech $dbm dBm") else if (tech != null) parts.add(tech)
        st.lastCellId?.let { parts.add("sel $it") }
        if (st.totalRejected() > 0) parts.add("${st.totalRejected()} ditolak")
        return parts.joinToString(" · ")
    }

    /**
     * Penjelasan bila pengukuran sudah [STALL_AFTER_MS] berjalan tapi belum ada titik. Null bila belum waktunya,
     * atau sudah ada titik. Alasan yang paling sering ditolak disebut lebih dulu; bila tidak ada penolakan sama
     * sekali, berarti GPS belum mengunci atau modem tidak memberi sel melayani.
     */
    fun stallHint(elapsedMs: Long, st: Stats, gotAnyPosition: Boolean): String? {
        if (elapsedMs < STALL_AFTER_MS || st.accepted > 0) return null
        if (!gotAnyPosition) {
            return "Belum ada posisi GPS setelah ${elapsedMs / 1000} detik. Keluar ke tempat terbuka dan pastikan Lokasi menyala."
        }
        val top = Reject.values().maxByOrNull { st.rejectedCount(it) }
        if (top != null && st.rejectedCount(top) > 0) {
            return when (top) {
                Reject.ACCURACY -> "Posisi GPS kurang akurat (lebih buruk dari ${MAX_ACCURACY_M.toInt()} m). Tunggu GPS mengunci atau pindah ke tempat terbuka."
                Reject.SPEED -> "HP melaju terlalu cepat (di atas ${(MAX_SPEED_MPS * 3.6f).toInt()} km/jam) untuk pengukuran yang tepat. Titik dicatat lagi saat melambat."
                Reject.STALE -> "Posisi GPS basi. Pastikan GPS menyala dan tidak dihemat baterai."
                Reject.MOCK -> "Lokasi tiruan sedang aktif; titik tiruan tidak dicatat."
                Reject.INVALID -> "Posisi GPS tidak valid."
            }
        }
        return "Posisi sudah ada, tetapi modem tidak memberi sel yang sedang melayani (3G/4G/5G). Coba matikan lalu nyalakan mode pesawat, atau cek izin telepon."
    }

    private fun inRange(v: Int?, lo: Int, hi: Int): Int? = if (v != null && v in lo..hi) v else null

    /** Umur pembacaan tidak diketahui (null) dianggap segar; selebihnya harus tidak lebih tua dari [MAX_CELL_AGE_MS]. */
    fun isFresh(ageMs: Long?): Boolean = ageMs == null || ageMs <= MAX_CELL_AGE_MS

    /** Median bilangan bulat; untuk jumlah genap, rata-rata dua nilai tengah dibulatkan. Kosong = null. */
    fun median(values: List<Int>): Int? {
        if (values.isEmpty()) return null
        val v = values.sorted()
        val n = v.size
        return if (n % 2 == 1) v[n / 2] else Math.round((v[n / 2 - 1] + v[n / 2]) / 2.0).toInt()
    }

    /**
     * Gabungkan beberapa pembacaan berturut-turut menjadi satu pembacaan per sel (median tiap metrik).
     * Sel yang muncul di kurang dari separuh pembacaan dibuang: biasanya sel tetangga yang lewat sebentar
     * atau pergantian sel di tengah pengukuran.
     */
    fun aggregate(samples: List<List<Cell>>): List<Cell> {
        val n = samples.size
        if (n == 0) return emptyList()
        val need = (n + 1) / 2
        val groups = LinkedHashMap<String, MutableList<Cell>>()
        for (readout in samples) {
            for (c in readout) {
                groups.getOrPut("${c.tech}|${c.cellId}|${c.registered}|${c.mccMnc}") { ArrayList() }.add(c)
            }
        }
        return groups.values.filter { it.size >= need }.map { g ->
            val merged = g[0].copy(
                rsrp = median(g.mapNotNull { it.rsrp }),
                rsrq = median(g.mapNotNull { it.rsrq }),
                sinr = median(g.mapNotNull { it.sinr }),
                rscp = median(g.mapNotNull { it.rscp }),
                rssi = median(g.mapNotNull { it.rssi }),
                ecNo = median(g.mapNotNull { it.ecNo }),
                samples = g.size,
            )
            val prim = g.mapNotNull { primaryDbm(it) }
            merged.copy(
                spreadDb = if (prim.size >= 2) (prim.maxOrNull() ?: 0) - (prim.minOrNull() ?: 0) else null,
            )
        }
    }

    /** Kuat sinyal utama sel: RSRP untuk 4G/5G, RSCP untuk 3G, bila tidak ada RSSI. */
    fun primaryDbm(c: Cell): Int? {
        val rsrp = inRange(c.rsrp, -140, -44)
        val rscp = inRange(c.rscp, -120, -24)
        val rssi = inRange(c.rssi, -120, -25)
        return when (c.tech) {
            "3G" -> rscp ?: rssi
            else -> rsrp ?: rssi
        }
    }

    /** "online" bila sinyal cukup baik, selain itu "watch". Tidak pernah "offline": sel masih melayani. */
    fun statusFor(dbm: Int): String = if (dbm >= -105) "online" else "watch"

    /**
     * Titik ukur untuk satu pembacaan. Kosong bila posisi tidak layak atau tidak ada sel melayani yang valid.
     * [seq] membuat id unik per pengiriman.
     */
    fun toRecords(fix: Fix, cells: List<Cell>, isoTime: String, seq: Long): List<JSONObject> {
        if (!fixUsable(fix)) return emptyList()
        val out = ArrayList<JSONObject>()
        for ((i, c) in cells.withIndex()) {
            if (!c.registered) continue
            if (c.tech != "3G" && c.tech != "4G" && c.tech != "5G") continue
            val dbm = primaryDbm(c) ?: continue
            val rsrq = inRange(c.rsrq, -43, 20)
            val sinr = inRange(c.sinr, -20, 40)
            val ecNo = inRange(c.ecNo, -35, 0)
            val label = c.cellId?.takeIf { it.isNotBlank() } ?: "tanpa-id"
            val parts = ArrayList<String>()
            fix.accuracyM?.let { parts.add("akurasi ±${Math.round(it)} m") }
            if (c.samples > 1) parts.add("median dari ${c.samples} pembacaan")
            c.spreadDb?.let { parts.add("sebaran $it dB") }
            val detail = if (parts.isEmpty()) "" else " (" + parts.joinToString(", ") + ")"
            val o = JSONObject()
            o.put("id", "$ID_PREFIX${c.tech.lowercase(Locale.ROOT)}-${label}-$seq-$i")
            o.put("name", "Ukur ${c.tech} · $label")
            o.put("kind", "measurement")
            o.put("networkTechnology", c.tech)
            o.put("lat", fix.lat)
            o.put("lon", fix.lon)
            o.put("rssiDbm", dbm)
            if (c.tech == "3G") {
                inRange(c.rscp, -120, -24)?.let { o.put("rscpDbm", it) }
                ecNo?.let { o.put("ecNoDb", it) }
            } else {
                inRange(c.rsrp, -140, -44)?.let { o.put("rsrpDbm", it) }
                rsrq?.let { o.put("rsrqDb", it) }
                sinr?.let { o.put("sinrDb", it) }
            }
            c.cellId?.takeIf { it.isNotBlank() }?.let { o.put("servingCellId", it) }
            c.mccMnc?.takeIf { it.isNotBlank() }?.let { o.put("operator", "MCC-MNC $it") }
            o.put("measuredAt", isoTime)
            o.put("status", statusFor(dbm))
            o.put("dataSource", "survey")
            o.put("notes", "Pengukuran nyata dari modem HP$detail")
            out.add(o)
        }
        return out
    }

    fun toJsonArray(records: List<JSONObject>): String = JSONArray(records).toString()

    /** Jarak dua titik (meter), rumus haversine. */
    fun distanceM(aLat: Double, aLon: Double, bLat: Double, bLon: Double): Double {
        val r = 6_371_000.0
        val dLat = Math.toRadians(bLat - aLat)
        val dLon = Math.toRadians(bLon - aLon)
        val h = sin(dLat / 2) * sin(dLat / 2) +
            cos(Math.toRadians(aLat)) * cos(Math.toRadians(bLat)) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * atan2(sqrt(h), sqrt(1 - h))
    }

    /** Kunci pembeda set sel melayani, untuk mendeteksi pergantian sel. */
    fun cellKey(cells: List<Cell>): String =
        cells.filter { it.registered }.joinToString("|") { "${it.tech}:${it.cellId}" }

    /**
     * Apakah pembacaan ini perlu dikirim ke peta. Laju dibatasi supaya peta tidak terus memuat ulang
     * (setiap pengiriman mengimpor ulang dataset) dan baterai tidak terkuras.
     */
    fun shouldPush(prev: Fix?, prevKey: String?, fix: Fix, key: String): Boolean {
        if (prev == null || prevKey == null) return true
        val dt = fix.atMs - prev.atMs
        if (dt < MIN_INTERVAL_MS) return false
        if (key != prevKey) return true
        if (dt >= MAX_INTERVAL_MS) return true
        return distanceM(prev.lat, prev.lon, fix.lat, fix.lon) >= MIN_MOVE_M
    }
}
