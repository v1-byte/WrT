package com.frostbyte.wrt.overlay

import org.json.JSONObject
import java.util.Locale

/**
 * Mengubah berkas database sel (format OpenCelliD: `radio,mcc,net,area,cell,unit,lon,lat,range,...`) menjadi titik
 * site untuk peta EME. Murni (hanya org.json) supaya bisa diuji lewat JVM.
 *
 * Mengapa lewat berkas dari pengguna: modem hanya memberi ID sel, bukan letak menara, dan WRT tidak boleh membuat
 * koneksi keluar. Pengguna mengunduh database sel sendiri (mis. dari OpenCelliD) lalu mengimpornya; seluruh pengolahan
 * terjadi di HP.
 *
 * Aturan:
 *  - kolom dicari menurut NAMA header, jadi urutan kolom bebas; kolom wajib: radio, mcc, net/mnc, cell/cid, lon, lat;
 *  - GSM dan CDMA dilewati (RF Atlas hanya mengenal 3G/4G/5G); UMTS = 3G, LTE = 4G, NR = 5G;
 *  - koordinat di luar rentang atau (0,0) dibuang;
 *  - bila posisi acuan diberikan, hanya sel dalam [radiusKm] yang dipakai, yang terdekat lebih dulu; selebihnya
 *    diambil dari awal berkas. Jumlah dibatasi [MAX_ROWS] karena tiap impor menulis ulang seluruh dataset peta.
 */
internal object CellDbImport {
    const val ID_PREFIX = "db-"
    const val MAX_ROWS = 3000
    const val DEFAULT_RADIUS_KM = 25.0

    data class Parsed(
        val rows: List<JSONObject>,
        /** Baris data yang dibaca (di luar header). */
        val scanned: Int,
        /** Baris yang cocok teknologi dan koordinatnya, sebelum disaring jarak dan dibatasi jumlah. */
        val valid: Int,
        /** Baris yang tidak dipakai karena formatnya rusak (bukan karena jarak). */
        val bad: Int,
    )

    private fun headerIndex(line: String): Map<String, Int> {
        val cols = line.trim().trimStart('\uFEFF').split(',').map { it.trim().lowercase(Locale.ROOT) }
        val m = HashMap<String, Int>()
        cols.forEachIndexed { i, c -> m.putIfAbsent(c, i) }
        return m
    }

    private fun col(h: Map<String, Int>, vararg names: String): Int? = names.firstNotNullOfOrNull { h[it] }

    private fun firstLine(text: String): String? =
        text.lineSequence().map { it.trim() }.firstOrNull { it.isNotEmpty() }

    /** Apakah teks ini berkas database sel (header lengkap), bukan data RF Atlas biasa. */
    fun looksLikeCellDb(text: String): Boolean {
        val first = firstLine(text) ?: return false
        if (first.startsWith("[") || first.startsWith("{")) return false
        val h = headerIndex(first)
        return col(h, "radio") != null && col(h, "mcc") != null && col(h, "net", "mnc") != null &&
            col(h, "cell", "cellid", "cid") != null && col(h, "lon", "lng", "longitude") != null &&
            col(h, "lat", "latitude") != null
    }

    private fun techFor(radio: String): String? = when (radio.trim().uppercase(Locale.ROOT)) {
        "UMTS", "WCDMA", "3G" -> "3G"
        "LTE", "4G" -> "4G"
        "NR", "5G" -> "5G"
        else -> null
    }

    fun parse(
        text: String,
        nearLat: Double? = null,
        nearLon: Double? = null,
        radiusKm: Double = DEFAULT_RADIUS_KM,
        maxRows: Int = MAX_ROWS,
    ): Parsed {
        val lines = text.lineSequence().map { it.trim() }.filter { it.isNotEmpty() }.iterator()
        if (!lines.hasNext()) return Parsed(emptyList(), 0, 0, 0)
        val h = headerIndex(lines.next())
        val iRadio = col(h, "radio") ?: return Parsed(emptyList(), 0, 0, 0)
        val iMcc = col(h, "mcc") ?: return Parsed(emptyList(), 0, 0, 0)
        val iNet = col(h, "net", "mnc") ?: return Parsed(emptyList(), 0, 0, 0)
        val iCell = col(h, "cell", "cellid", "cid") ?: return Parsed(emptyList(), 0, 0, 0)
        val iLon = col(h, "lon", "lng", "longitude") ?: return Parsed(emptyList(), 0, 0, 0)
        val iLat = col(h, "lat", "latitude") ?: return Parsed(emptyList(), 0, 0, 0)
        val iArea = col(h, "area", "lac", "tac")
        val iRange = col(h, "range")
        val need = maxOf(iRadio, iMcc, iNet, iCell, iLon, iLat) + 1

        class Cand(val dist: Double, val rec: JSONObject)
        val cands = ArrayList<Cand>()
        val seen = HashSet<String>()
        var scanned = 0
        var valid = 0
        var bad = 0
        val useNear = nearLat != null && nearLon != null
        while (lines.hasNext()) {
            val parts = lines.next().split(',')
            scanned++
            if (parts.size < need) { bad++; continue }
            val tech = techFor(parts[iRadio]) ?: continue // GSM/CDMA: bukan rusak, hanya tidak dikenal
            val mcc = parts[iMcc].trim().toIntOrNull()
            val net = parts[iNet].trim().toIntOrNull()
            val cell = parts[iCell].trim().toLongOrNull()
            val lon = parts[iLon].trim().toDoubleOrNull()
            val lat = parts[iLat].trim().toDoubleOrNull()
            if (mcc == null || net == null || cell == null || cell <= 0 || lon == null || lat == null) { bad++; continue }
            if (lat !in -90.0..90.0 || lon !in -180.0..180.0 || (lat == 0.0 && lon == 0.0)) { bad++; continue }
            valid++
            val dist = if (useNear) LiveRfRows.distanceM(nearLat!!, nearLon!!, lat, lon) else 0.0
            if (useNear && dist > radiusKm * 1000.0) continue
            val id = "$ID_PREFIX${tech.lowercase(Locale.ROOT)}-$mcc-$net-$cell"
            if (!seen.add(id)) continue
            val area = iArea?.let { parts.getOrNull(it)?.trim() }.orEmpty()
            val range = iRange?.let { parts.getOrNull(it)?.trim()?.toIntOrNull() }
            val o = JSONObject()
            o.put("id", id)
            o.put("name", "Menara DB · $tech · $cell")
            o.put("kind", "cell-site")
            o.put("networkTechnology", tech)
            o.put("lat", lat)
            o.put("lon", lon)
            o.put("operator", "MCC-MNC $mcc-$net")
            o.put("cellId", cell.toString())
            o.put("siteId", "DB-$mcc-$net" + if (area.isNotEmpty()) "-$area" else "")
            o.put("status", "online")
            o.put("dataSource", "imported")
            val acc = if (range != null && range > 0) " Rentang ±$range m menurut sumber." else ""
            o.put("notes", "Dari database sel milik pengguna (mis. OpenCelliD); posisi adalah perkiraan sumber, bukan data operator.$acc")
            cands.add(Cand(dist, o))
        }
        val picked = if (useNear) cands.sortedBy { it.dist }.take(maxRows) else cands.take(maxRows)
        return Parsed(picked.map { it.rec }, scanned, valid, bad)
    }
}
