package com.frostbyte.wrt.overlay

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SiteEstimatorTest {
    private val towerLat = -5.1400
    private val towerLon = 119.4300

    /** Titik ukur 4G sel [cell] di [dxM] meter timur dan [dyM] meter utara dari menara, dengan kuat sinyal [dbm]. */
    private fun m(cell: String, dxM: Double, dyM: Double, dbm: Int, n: Int = 0, op: String = "MCC-MNC 510-10"): JSONObject =
        JSONObject()
            .put("id", "live-4g-$cell-$n-0")
            .put("kind", "measurement")
            .put("networkTechnology", "4G")
            .put("lat", towerLat + dyM / 111_320.0)
            .put("lon", towerLon + dxM / (111_320.0 * Math.cos(Math.toRadians(towerLat))))
            .put("rssiDbm", dbm)
            .put("servingCellId", cell)
            .put("operator", op)

    /** Sinyal turun menurut jarak ke menara (model sederhana, cukup untuk uji arah). */
    private fun around(cell: String, radiusM: Double, count: Int): List<JSONObject> =
        (0 until count).map { i ->
            val a = 2 * Math.PI * i / count
            val x = radiusM * Math.cos(a)
            val y = radiusM * Math.sin(a)
            m(cell, x, y, -70 - (20 * Math.log10(radiusM.coerceAtLeast(10.0) / 10.0)).toInt(), i)
        }

    private fun err(o: JSONObject): Double =
        LiveRfRows.distanceM(towerLat, towerLon, o.getDouble("lat"), o.getDouble("lon"))

    @Test fun titikMengelilingiMenaraMenghasilkanPerkiraanDekatMenara() {
        // Titik terkuat ada di dekat menara; yang jauh lebih lemah dan tidak dihitung (hanya 8 terkuat).
        val rows = listOf(
            m("100", 20.0, 10.0, -60, 1), m("100", -15.0, 25.0, -62, 2), m("100", 5.0, -30.0, -63, 3),
            m("100", 60.0, 0.0, -75, 4), m("100", -80.0, 20.0, -80, 5), m("100", 0.0, 400.0, -100, 6),
        )
        val out = SiteEstimator.estimate(rows, emptySet(), "2026-12-18T00:00:00Z")
        assertEquals(1, out.size)
        assertTrue("galat ${err(out[0])} m", err(out[0]) < 40.0)
        assertEquals("cell-site", out[0].getString("kind"))
        assertEquals("est-site-4g-51010-100", out[0].getString("id"))
        assertEquals("100", out[0].getString("cellId"))
        assertEquals("survey", out[0].getString("dataSource"))
        assertEquals("MCC-MNC 510-10", out[0].getString("operator"))
    }

    @Test fun terlaluSedikitTitikTidakDiperkirakan() {
        assertTrue(SiteEstimator.estimate(listOf(m("1", 0.0, 0.0, -60, 1), m("1", 200.0, 0.0, -70, 2)), emptySet(), "t").isEmpty())
    }

    @Test fun titikBerdekatanTidakDiperkirakan() {
        // Semua titik dalam 30 m: letak menara tidak bisa dibedakan dari letak HP.
        val rows = listOf(m("1", 0.0, 0.0, -60, 1), m("1", 10.0, 5.0, -61, 2), m("1", -10.0, 8.0, -62, 3), m("1", 5.0, -20.0, -63, 4))
        assertTrue(SiteEstimator.estimate(rows, emptySet(), "t").isEmpty())
    }

    @Test fun selYangSudahPunyaSiteDariDatabaseDilewati() {
        val rows = around("200", 300.0, 8)
        assertEquals(1, SiteEstimator.estimate(rows, emptySet(), "t").size)
        assertTrue(SiteEstimator.estimate(rows, setOf(SiteEstimator.cellKey("4G", "200")), "t").isEmpty())
    }

    @Test fun keyakinanTidakPernahTinggiDanTergantungJumlahDanSebaran() {
        val few = SiteEstimator.estimate(listOf(m("1", 0.0, 0.0, -60, 1), m("1", 100.0, 0.0, -65, 2), m("1", 0.0, 100.0, -66, 3)), emptySet(), "t")[0]
        assertTrue(few.getString("notes").contains("Keyakinan rendah"))
        val many = SiteEstimator.estimate(around("2", 400.0, 12), emptySet(), "t")[0]
        assertTrue(many.getString("notes").contains("Keyakinan sedang"))
        assertTrue(many.getString("notes").contains("PERKIRAAN KASAR"))
        assertTrue(!many.getString("notes").contains("tinggi"))
    }

    @Test fun barisBukanTitikNyataDiabaikan() {
        val other = JSONObject().put("id", "meas-4g-001").put("kind", "measurement").put("networkTechnology", "4G")
            .put("lat", towerLat).put("lon", towerLon).put("rssiDbm", -80).put("servingCellId", "9")
        val site = JSONObject().put("id", "live-x").put("kind", "cell-site").put("networkTechnology", "4G")
            .put("lat", towerLat).put("lon", towerLon).put("rssiDbm", -80).put("servingCellId", "9")
        assertTrue(SiteEstimator.estimate(listOf(other, other, other, site), emptySet(), "t").isEmpty())
    }

    @Test fun selBerbedaDanOperatorBerbedaDipisah() {
        val rows = around("10", 300.0, 6) + around("11", 300.0, 6) + around("10", 300.0, 6).map { JSONObject(it.toString()).put("operator", "MCC-MNC 510-11").put("id", "live-4g-10-x-" + it.getString("id")) }
        val out = SiteEstimator.estimate(rows, emptySet(), "t")
        assertEquals(3, out.size)
    }

    @Test fun jumlahSiteDibatasi() {
        val rows = (1..60).flatMap { around("c$it", 300.0, 4) }
        assertEquals(SiteEstimator.MAX_SITES, SiteEstimator.estimate(rows, emptySet(), "t").size)
    }
}
