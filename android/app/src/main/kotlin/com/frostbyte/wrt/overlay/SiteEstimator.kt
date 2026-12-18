package com.frostbyte.wrt.overlay

import org.json.JSONObject
import java.util.Locale
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.pow

/**
 * Memperkirakan letak site (menara) dari titik ukur nyata, tanpa data luar. Murni (hanya org.json).
 *
 * Metode: titik ukur satu sel dikelompokkan menurut teknologi, ID sel, dan operator. Posisi site diperkirakan sebagai
 * rata-rata berbobot dari [TOP_K] titik TERKUAT (bobot = daya relatif, 3 dB = dua kali lipat): makin kuat sinyal,
 * makin dekat ke menara. Ini perkiraan kasar, bukan hasil triangulasi sungguhan, dan bias bila pengukuran hanya
 * dilakukan di satu sisi menara. Karena itu:
 *  - butuh minimal [MIN_POINTS] titik dan sebaran titik minimal [MIN_SPREAD_M] m; bila semua titik berdekatan,
 *    letak menara tidak bisa dibedakan dari letak HP, jadi tidak ada perkiraan;
 *  - sel yang sudah punya site dari database sel pengguna ([knownCells]) tidak diperkirakan;
 *  - tiap hasil diberi tingkat keyakinan "rendah" atau "sedang", jarak sebaran titik terkuat, dan catatan jelas
 *    bahwa ini perkiraan; keyakinan tidak pernah "tinggi".
 */
internal object SiteEstimator {
    const val SITE_PREFIX = "est-site-"
    const val MIN_POINTS = 3
    const val MIN_SPREAD_M = 60.0
    const val TOP_K = 8
    const val MAX_SITES = 40

    /** Titik dengan jumlah dan sebaran ini ke atas disebut keyakinan "sedang". */
    const val MEDIUM_POINTS = 6
    const val MEDIUM_SPREAD_M = 150.0

    /** Batas titik per sel yang dihitung (yang terkuat), supaya hitung sebaran tetap ringan. */
    private const val MAX_POINTS_PER_CELL = 200

    private class P(val lat: Double, val lon: Double, val dbm: Int)

    /** Kunci sel yang dipakai [knownCells], mis. "4G|12345678". */
    fun cellKey(tech: String, cellId: String): String = "$tech|$cellId"

    fun estimate(rows: List<JSONObject>, knownCells: Set<String>, isoTime: String): List<JSONObject> {
        val groups = LinkedHashMap<String, MutableList<P>>()
        val meta = HashMap<String, Triple<String, String, String?>>() // tech, cellId, operator
        for (r in rows) {
            if (r.optString("kind") != "measurement") continue
            if (!r.optString("id").startsWith(LiveRfRows.ID_PREFIX)) continue
            val tech = r.optString("networkTechnology")
            val cell = r.optString("servingCellId")
            if (tech.isEmpty() || cell.isEmpty()) continue
            if (!r.has("lat") || !r.has("lon") || !r.has("rssiDbm")) continue
            if (cellKey(tech, cell) in knownCells) continue
            val op = r.optString("operator").ifEmpty { null }
            val key = "$tech|$cell|${op ?: ""}"
            groups.getOrPut(key) { ArrayList() }.add(P(r.getDouble("lat"), r.getDouble("lon"), r.getInt("rssiDbm")))
            meta[key] = Triple(tech, cell, op)
        }
        val out = ArrayList<Pair<Int, JSONObject>>()
        for ((key, all) in groups) {
            if (all.size < MIN_POINTS) continue
            val pts = all.sortedByDescending { it.dbm }.take(MAX_POINTS_PER_CELL)
            val spread = maxSpreadM(pts)
            if (spread < MIN_SPREAD_M) continue
            val (tech, cell, op) = meta.getValue(key)
            out.add(all.size to record(pts, all.size, spread, tech, cell, op, isoTime))
        }
        return out.sortedByDescending { it.first }.take(MAX_SITES).map { it.second }
    }

    private fun metersPerDegLon(lat: Double) = 111_320.0 * cos(Math.toRadians(lat))

    private fun maxSpreadM(pts: List<P>): Double {
        var best = 0.0
        for (i in pts.indices) for (j in i + 1 until pts.size) {
            val d = LiveRfRows.distanceM(pts[i].lat, pts[i].lon, pts[j].lat, pts[j].lon)
            if (d > best) best = d
        }
        return best
    }

    private fun record(
        sorted: List<P>,
        count: Int,
        spreadM: Double,
        tech: String,
        cell: String,
        op: String?,
        isoTime: String,
    ): JSONObject {
        val top = sorted.take(TOP_K) // sudah urut dari yang terkuat
        val ref = top[0]
        val mLon = metersPerDegLon(ref.lat)
        var sw = 0.0
        var sx = 0.0
        var sy = 0.0
        val local = top.map { p ->
            val w = 10.0.pow((p.dbm - ref.dbm) / 10.0)
            val x = (p.lon - ref.lon) * mLon
            val y = (p.lat - ref.lat) * 111_320.0
            sw += w; sx += w * x; sy += w * y
            Triple(x, y, w)
        }
        val cx = sx / sw
        val cy = sy / sw
        val lat = ref.lat + cy / 111_320.0
        val lon = ref.lon + cx / mLon
        val radius = local.sumOf { (x, y, w) -> w * hypot(x - cx, y - cy) } / sw
        val medium = count >= MEDIUM_POINTS && spreadM >= MEDIUM_SPREAD_M
        val conf = if (medium) "sedang" else "rendah"
        val o = JSONObject()
        // Operator ikut di id: ID sel yang sama pada dua operator bukan satu site.
        val opTag = op?.filter { it.isDigit() }.orEmpty()
        o.put("id", "$SITE_PREFIX${tech.lowercase(Locale.ROOT)}-" + (if (opTag.isNotEmpty()) "$opTag-" else "") + cell)
        o.put("name", "Perkiraan site · $tech · $cell")
        o.put("kind", "cell-site")
        o.put("networkTechnology", tech)
        o.put("lat", lat)
        o.put("lon", lon)
        o.put("rssiDbm", ref.dbm)
        o.put("cellId", cell)
        o.put("siteId", "EST-$cell")
        op?.let { o.put("operator", it) }
        o.put("status", "online")
        o.put("measuredAt", isoTime)
        o.put("dataSource", "survey")
        o.put(
            "notes",
            "PERKIRAAN KASAR dari $count titik ukur (rata-rata berbobot $TOP_K titik terkuat, sebaran titik ${Math.round(spreadM)} m, " +
                "simpangan titik terkuat ±${Math.round(radius)} m). Keyakinan $conf. Bukan lokasi menara sebenarnya; " +
                "impor database sel untuk posisi yang lebih baik.",
        )
        return o
    }
}
