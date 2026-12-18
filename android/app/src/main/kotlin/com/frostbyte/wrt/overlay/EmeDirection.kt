package com.frostbyte.wrt.overlay

import org.json.JSONObject
import java.util.Locale
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Hitungan arah dan posisi sumber sinyal WiFi untuk EME. Murni (hanya org.json) supaya bisa diuji lewat JVM.
 *
 * HP tidak punya antena berarah, jadi arah tidak dibaca langsung dari gelombang. Dua cara yang jujur dipakai:
 *
 *  1. SAPUAN (putar badan di tempat). HP dipegang di depan dada lalu diputar pelan 360°. Saat HP menghadap router,
 *     tubuh ada di belakang HP dan tidak menghalangi, jadi sinyal paling kuat; saat membelakangi, tubuh menghalangi
 *     dan sinyal turun beberapa dB. Rata-rata daya per sektor 30° dan arah sektor terkuat menjadi arah perkiraan.
 *     Tidak butuh GPS, jadi jalan di dalam gedung. Selisih antar-arah hanya beberapa dB, sehingga keyakinan
 *     tidak pernah "tinggi" dan hasil bisa terbalik bila tubuh bukan penghalang utama (mis. dinding di satu sisi).
 *
 *  2. JALAN (butuh GPS). Tiap sampel menyimpan posisi dan kuat sinyal. Posisi sumber dicari dengan model redaman
 *     jarak (RSSI = A − 10·n·log10(d)), A bebas, mencari titik yang paling cocok dengan semua sampel.
 *     Jalur lurus menghasilkan dua kemungkinan (cermin), jadi jalur harus berkelok; bila tidak, keyakinan diturunkan.
 *
 * Jarak dari RSSI saja adalah kisaran kasar (dinding, perabot, dan antena mengubahnya berkali-kali lipat).
 */
internal object EmeDirection {
    const val BINS = 12
    const val BIN_DEG = 360.0 / BINS

    /** Sapuan: sektor terisi minimal, jumlah sampel minimal, dan selisih terkuat–terlemah (dB). */
    const val MIN_SWEEP_BINS = 8
    const val MIN_SWEEP_SAMPLES = 16
    const val LOW_CONTRAST_DB = 3.0
    const val MEDIUM_CONTRAST_DB = 7.0

    /** Jalan: syarat sampel, sebaran, dan variasi kuat sinyal. */
    const val MIN_WALK_SAMPLES = 8
    const val MIN_WALK_SPREAD_M = 6.0
    const val MIN_WALK_RSSI_RANGE_DB = 6
    const val MEDIUM_WALK_SAMPLES = 14
    const val MEDIUM_WALK_MINOR_M = 8.0
    const val MEDIUM_WALK_RMS_DB = 4.0
    const val MAX_WALK_SAMPLES = 120

    /** Model redaman: A diambil bebas, eksponen n kompromi dalam gedung/luar. */
    const val PATH_LOSS_N = 2.7
    const val REF_RSSI_1M = -40.0

    const val SOURCE_ID_PREFIX = "est-site-wifi-"

    enum class Confidence(val label: String) {
        NONE("belum ada"),
        LOW("rendah"),
        MEDIUM("sedang"),
    }

    class Sample(
        val rssi: Int,
        val headingDeg: Double,
        val lat: Double? = null,
        val lon: Double? = null,
        val atMs: Long = 0L,
    )

    class Sweep(
        /** Arah (derajat dari utara, searah jarum jam) atau null bila belum cukup data. */
        val bearingDeg: Double?,
        val confidence: Confidence,
        val contrastDb: Double,
        val coveredBins: Int,
        /** Daya rata-rata tiap sektor (dBm), NaN bila kosong. Indeks 0 = sektor berpusat di utara. */
        val binDbm: DoubleArray,
        val note: String,
    )

    class Source(
        val lat: Double,
        val lon: Double,
        val radiusM: Double,
        val confidence: Confidence,
        val rmsDb: Double,
        val note: String,
    )

    // ---- Sudut dan jarak ----

    fun norm360(d: Double): Double {
        val r = d % 360.0
        return if (r < 0) r + 360.0 else r
    }

    /** Selisih bertanda a − b dalam (−180, 180]. */
    fun diff180(a: Double, b: Double): Double {
        var d = norm360(a - b)
        if (d > 180.0) d -= 360.0
        return d
    }

    fun distanceM(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val r = 6_371_000.0
        val p1 = Math.toRadians(lat1)
        val p2 = Math.toRadians(lat2)
        val dp = p2 - p1
        val dl = Math.toRadians(lon2 - lon1)
        val a = sin(dp / 2).pow(2) + cos(p1) * cos(p2) * sin(dl / 2).pow(2)
        return 2 * r * asin(min(1.0, sqrt(a)))
    }

    /** Arah awal dari titik 1 ke titik 2, derajat dari utara searah jarum jam. */
    fun bearingDeg(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val p1 = Math.toRadians(lat1)
        val p2 = Math.toRadians(lat2)
        val dl = Math.toRadians(lon2 - lon1)
        val y = sin(dl) * cos(p2)
        val x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
        return norm360(Math.toDegrees(atan2(y, x)))
    }

    /** Penghalus sudut melingkar (359° dan 1° dirata-rata jadi 0°, bukan 180°). [alpha] 0..1, makin besar makin cepat. */
    fun smoothAngle(prev: Double?, next: Double, alpha: Double): Double {
        if (prev == null) return norm360(next)
        return norm360(prev + alpha.coerceIn(0.0, 1.0) * diff180(next, prev))
    }

    fun compassName(deg: Double): String {
        val names = arrayOf("U", "TL", "T", "TG", "S", "BD", "B", "BL")
        return names[((norm360(deg) + 22.5) / 45.0).toInt() % 8]
    }

    /** Kisaran jarak kasar dari RSSI. Hasilnya perkiraan, bukan ukuran. */
    fun roughDistanceM(rssi: Int, a: Double = REF_RSSI_1M, n: Double = PATH_LOSS_N): Double =
        10.0.pow((a - rssi) / (10.0 * n)).coerceIn(0.5, 500.0)

    fun distanceLabel(m: Double): String = when {
        m < 2.0 -> "sangat dekat (< 2 m)"
        m < 10.0 -> "± ${Math.round(m)} m"
        m < 100.0 -> "± ${Math.round(m / 5.0) * 5} m"
        else -> "> 100 m"
    }

    // ---- Sapuan ----

    private fun mw(dbm: Double) = 10.0.pow(dbm / 10.0)
    private fun dbm(mw: Double) = 10.0 * log10(mw)

    fun sweep(samples: List<Sample>): Sweep {
        val sum = DoubleArray(BINS)
        val cnt = IntArray(BINS)
        for (s in samples) {
            val b = (((norm360(s.headingDeg) + BIN_DEG / 2) / BIN_DEG).toInt()) % BINS
            sum[b] += mw(s.rssi.toDouble())
            cnt[b]++
        }
        val bin = DoubleArray(BINS) { if (cnt[it] > 0) dbm(sum[it] / cnt[it]) else Double.NaN }
        val covered = cnt.count { it > 0 }
        if (samples.size < MIN_SWEEP_SAMPLES || covered < MIN_SWEEP_BINS) {
            return Sweep(
                null, Confidence.NONE, 0.0, covered, bin,
                "Putar badan pelan-pelan 360° ($covered/$BINS arah terisi, ${samples.size}/$MIN_SWEEP_SAMPLES sampel).",
            )
        }
        val filled = bin.filter { !it.isNaN() }
        val hi = filled.max()
        val lo = filled.min()
        val contrast = hi - lo
        if (contrast < LOW_CONTRAST_DB) {
            return Sweep(
                null, Confidence.NONE, contrast, covered, bin,
                "Sinyal hampir sama di semua arah (selisih ${fmt1(contrast)} dB). Coba mode Jalan, atau putar lebih lambat dengan HP di depan dada.",
            )
        }
        // Rata-rata vektor berbobot daya relatif terhadap sektor terkuat.
        var vx = 0.0
        var vy = 0.0
        for (i in 0 until BINS) {
            if (bin[i].isNaN()) continue
            val w = 10.0.pow((bin[i] - hi) / 10.0)
            val a = Math.toRadians(i * BIN_DEG)
            vx += w * sin(a)
            vy += w * cos(a)
        }
        val bearing = norm360(Math.toDegrees(atan2(vx, vy)))
        val conf = if (contrast >= MEDIUM_CONTRAST_DB && covered >= BINS - 2) Confidence.MEDIUM else Confidence.LOW
        return Sweep(
            bearing, conf, contrast, covered, bin,
            "Perkiraan dari tubuh sebagai penghalang: sinyal paling kuat saat HP menghadap ${Math.round(bearing)}° (${compassName(bearing)}), selisih ${fmt1(contrast)} dB.",
        )
    }

    // ---- Jalan: posisi sumber ----

    private fun metersPerDegLon(lat: Double) = 111_320.0 * cos(Math.toRadians(lat))

    /**
     * Cari titik sumber yang paling cocok dengan model redaman. Null bila sampel belum cukup;
     * alasannya ada di [whyNot].
     */
    fun locate(samples: List<Sample>): Source? = locateOrWhy(samples).first

    fun whyNot(samples: List<Sample>): String? = locateOrWhy(samples).second

    private fun locateOrWhy(all: List<Sample>): Pair<Source?, String?> {
        val pts = all.filter { it.lat != null && it.lon != null }.takeLast(MAX_WALK_SAMPLES)
        if (pts.size < MIN_WALK_SAMPLES) {
            return null to "Jalan sambil memegang HP: ${pts.size}/$MIN_WALK_SAMPLES titik posisi terkumpul."
        }
        val lat0 = pts.map { it.lat!! }.average()
        val lon0 = pts.map { it.lon!! }.average()
        val mLon = metersPerDegLon(lat0)
        val xs = DoubleArray(pts.size) { (pts[it].lon!! - lon0) * mLon }
        val ys = DoubleArray(pts.size) { (pts[it].lat!! - lat0) * 111_320.0 }
        val rs = DoubleArray(pts.size) { pts[it].rssi.toDouble() }

        val spread = maxPairM(xs, ys)
        if (spread < MIN_WALK_SPREAD_M) {
            return null to "Titik terlalu berdekatan (${Math.round(spread)} m). Berjalanlah minimal ${MIN_WALK_SPREAD_M.toInt()} m."
        }
        val range = (rs.max() - rs.min())
        if (range < MIN_WALK_RSSI_RANGE_DB) {
            return null to "Kuat sinyal hampir sama di semua titik (selisih ${range.toInt()} dB). Berjalan lebih jauh atau ke arah lain."
        }
        val minor = minorExtentM(xs, ys)

        // Kotak pencarian: sebaran titik ditambah 80 m ke segala sisi.
        val pad = 80.0
        var x0 = xs.min() - pad
        var x1 = xs.max() + pad
        var y0 = ys.min() - pad
        var y1 = ys.max() + pad
        var step = max(2.0, max(x1 - x0, y1 - y0) / 60.0)
        var bx = 0.0
        var by = 0.0
        var best = Double.MAX_VALUE
        repeat(3) {
            var x = x0
            while (x <= x1) {
                var y = y0
                while (y <= y1) {
                    val c = cost(xs, ys, rs, x, y)
                    if (c < best) { best = c; bx = x; by = y }
                    y += step
                }
                x += step
            }
            // Perhalus di sekitar titik terbaik.
            x0 = bx - step; x1 = bx + step; y0 = by - step; y1 = by + step
            step /= 4.0
        }
        val rms = sqrt(best / pts.size)
        val edge = bx <= xs.min() - pad + 3.0 || bx >= xs.max() + pad - 3.0 ||
            by <= ys.min() - pad + 3.0 || by >= ys.max() + pad - 3.0
        val radius = bestRadius(rms, xs, ys, bx, by)
        val medium = pts.size >= MEDIUM_WALK_SAMPLES && minor >= MEDIUM_WALK_MINOR_M &&
            rms <= MEDIUM_WALK_RMS_DB && !edge
        val conf = if (medium) Confidence.MEDIUM else Confidence.LOW
        val why = buildList {
            if (minor < MEDIUM_WALK_MINOR_M) add("jalur terlalu lurus (sisi ${Math.round(minor)} m), posisi bisa tercermin")
            if (rms > MEDIUM_WALK_RMS_DB) add("sinyal tidak mengikuti jarak dengan rapi (galat ${fmt1(rms)} dB, mungkin terhalang dinding)")
            if (edge) add("sumber mungkin lebih jauh dari area yang dicari")
            if (pts.size < MEDIUM_WALK_SAMPLES) add("baru ${pts.size} titik")
        }
        val note = "Perkiraan dari ${pts.size} titik berjalan, sebaran ${Math.round(spread)} m, simpangan ±${Math.round(radius)} m." +
            (if (why.isNotEmpty()) " Keyakinan ${conf.label}: ${why.joinToString("; ")}." else " Keyakinan sedang.")
        return Source(lat0 + by / 111_320.0, lon0 + bx / mLon, radius, conf, rms, note) to null
    }

    private fun cost(xs: DoubleArray, ys: DoubleArray, rs: DoubleArray, px: Double, py: Double): Double {
        val n = xs.size
        val m = DoubleArray(n)
        var a = 0.0
        for (i in 0 until n) {
            val d = max(1.0, hypot(xs[i] - px, ys[i] - py))
            m[i] = 10.0 * PATH_LOSS_N * log10(d)
            a += rs[i] + m[i]
        }
        a /= n
        var c = 0.0
        for (i in 0 until n) {
            val r = rs[i] + m[i] - a
            c += r * r
        }
        return c
    }

    /** Simpangan jarak kasar: galat dB diubah ke faktor jarak, lalu dikalikan jarak rata-rata ke sumber. */
    private fun bestRadius(rms: Double, xs: DoubleArray, ys: DoubleArray, px: Double, py: Double): Double {
        var d = 0.0
        for (i in xs.indices) d += hypot(xs[i] - px, ys[i] - py)
        d /= xs.size
        return d * (10.0.pow(rms / (10.0 * PATH_LOSS_N)) - 1.0)
    }

    private fun maxPairM(xs: DoubleArray, ys: DoubleArray): Double {
        var best = 0.0
        for (i in xs.indices) for (j in i + 1 until xs.size) best = max(best, hypot(xs[i] - xs[j], ys[i] - ys[j]))
        return best
    }

    /** Lebar jalur pada sumbu terpendek (nilai eigen terkecil dari kovarians), meter. */
    private fun minorExtentM(xs: DoubleArray, ys: DoubleArray): Double {
        val n = xs.size
        val mx = xs.average()
        val my = ys.average()
        var sxx = 0.0; var syy = 0.0; var sxy = 0.0
        for (i in 0 until n) {
            val dx = xs[i] - mx; val dy = ys[i] - my
            sxx += dx * dx; syy += dy * dy; sxy += dx * dy
        }
        sxx /= n; syy /= n; sxy /= n
        val tr = sxx + syy
        val det = sxx * syy - sxy * sxy
        val minEig = tr / 2 - sqrt(max(0.0, tr * tr / 4 - det))
        return 4.0 * sqrt(max(0.0, minEig)) // ±2σ sebagai lebar
    }


    /** Titik [distM] meter dari (lat, lon) ke arah [bearing]. Pendekatan datar, cukup untuk jarak ratusan meter. */
    fun project(lat: Double, lon: Double, bearing: Double, distM: Double): Pair<Double, Double> {
        val a = Math.toRadians(bearing)
        val dLat = distM * cos(a) / 111_320.0
        val dLon = distM * sin(a) / metersPerDegLon(lat)
        return (lat + dLat) to (lon + dLon)
    }

    /**
     * Titik sumber dari hasil sapuan: posisi HP digeser sejauh jarak kasar dari RSSI ke arah sapuan.
     * Sangat kasar (jarak dari RSSI bisa meleset berkali-kali lipat), jadi keyakinan selalu rendah.
     */
    fun sourceFromSweep(sweep: Sweep, lat: Double, lon: Double, rssi: Int): Source? {
        val b = sweep.bearingDeg ?: return null
        val d = roughDistanceM(rssi)
        val (la, lo) = project(lat, lon, b, d)
        val radius = d * 0.7 + 3.0
        return Source(
            la, lo, radius, Confidence.LOW, Double.NaN,
            "Arah ${Math.round(b)}° dari sapuan, jarak ${distanceLabel(d)} dari RSSI $rssi dBm (kisaran kasar). Untuk titik yang lebih baik, ganti ke mode Jalan.",
        )
    }

    // ---- Simpul peta ----

    /** Simpul "access-point" RF Atlas dari perkiraan sumber. Id berawalan [SOURCE_ID_PREFIX] ikut terhapus oleh tombol hapus titik ukur. */
    fun sourceNode(
        bssid: String,
        ssid: String,
        freqMhz: Int?,
        rssi: Int?,
        src: Source,
        isoTime: String,
    ): JSONObject {
        val o = JSONObject()
        o.put("id", SOURCE_ID_PREFIX + bssid.lowercase(Locale.ROOT).replace(":", ""))
        o.put("name", "Perkiraan WiFi · " + ssid.ifBlank { "(tersembunyi)" })
        o.put("kind", "access-point")
        o.put("lat", src.lat)
        o.put("lon", src.lon)
        o.put("frequencyMHz", freqMhz ?: 2437)
        o.put("bandwidthMHz", 20)
        o.put("powerDbm", 20)
        if (rssi != null) o.put("rssiDbm", rssi)
        o.put("status", "online")
        o.put("measuredAt", isoTime)
        o.put("dataSource", "survey")
        o.put("notes", "PERKIRAAN KASAR posisi sumber WiFi $bssid. ${src.note} Bukan lokasi pasti.")
        return o
    }

    private fun fmt1(v: Double) = String.format(Locale.US, "%.1f", v)
}
