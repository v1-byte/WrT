package com.frostbyte.wrt.overlay

import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LiveRfRowsTest {
    private val fix = LiveRfRows.Fix(-5.1477, 119.4327, 12f, mock = false, atMs = 100_000L)
    private val lte = LiveRfRows.Cell(
        tech = "4G", registered = true, cellId = "12345678", mccMnc = "510-10",
        rsrp = -95, rsrq = -11, sinr = 9, rssi = -70,
    )

    @Test fun titikTiruanTidakPernahDicatat() {
        val mock = fix.copy(mock = true)
        assertFalse(LiveRfRows.fixUsable(mock))
        assertTrue(LiveRfRows.toRecords(mock, listOf(lte), "2026-12-18T00:00:00Z", 1).isEmpty())
    }

    @Test fun akurasiBurukDanKoordinatNolDibuang() {
        assertFalse(LiveRfRows.fixUsable(fix.copy(accuracyM = 250f)))
        assertFalse(LiveRfRows.fixUsable(fix.copy(accuracyM = 31f)))
        assertTrue(LiveRfRows.fixUsable(fix.copy(accuracyM = 30f)))
        assertTrue(LiveRfRows.fixUsable(fix.copy(accuracyM = 8f)))
        assertTrue(LiveRfRows.fixUsable(fix.copy(accuracyM = null)))
        assertFalse(LiveRfRows.fixUsable(fix.copy(lat = 0.0, lon = 0.0)))
        assertFalse(LiveRfRows.fixUsable(fix.copy(lat = 91.0)))
    }

    @Test fun selLteMenjadiTitikUkurSurvei() {
        val r = LiveRfRows.toRecords(fix, listOf(lte), "2026-12-18T00:00:00Z", 7)
        assertEquals(1, r.size)
        val o = r[0]
        assertEquals("live-4g-12345678-7-0", o.getString("id"))
        assertEquals("measurement", o.getString("kind"))
        assertEquals("4G", o.getString("networkTechnology"))
        assertEquals("survey", o.getString("dataSource"))
        assertEquals(-95, o.getInt("rsrpDbm"))
        assertEquals(-95, o.getInt("rssiDbm"))
        assertEquals(-11, o.getInt("rsrqDb"))
        assertEquals(9, o.getInt("sinrDb"))
        assertEquals("12345678", o.getString("servingCellId"))
        assertEquals("MCC-MNC 510-10", o.getString("operator"))
        assertEquals("online", o.getString("status"))
        assertTrue(o.getString("id").startsWith(LiveRfRows.ID_PREFIX))
    }

    @Test fun selTigaGMemakaiRscpDanEcNo() {
        val w = LiveRfRows.Cell("3G", true, "4321", null, rscp = -100, ecNo = -8)
        val o = LiveRfRows.toRecords(fix, listOf(w), "t", 1)[0]
        assertEquals(-100, o.getInt("rscpDbm"))
        assertEquals(-8, o.getInt("ecNoDb"))
        assertEquals(-100, o.getInt("rssiDbm"))
        assertFalse(o.has("rsrpDbm"))
    }

    @Test fun hanyaSelMelayaniDanTeknologiDikenal() {
        val neighbour = lte.copy(registered = false, cellId = "999")
        val gsm = LiveRfRows.Cell("2G", true, "1", null, rssi = -80)
        assertTrue(LiveRfRows.toRecords(fix, listOf(neighbour, gsm), "t", 1).isEmpty())
    }

    @Test fun nilaiDiLuarRentangDibuangBukanDitebak() {
        val bad = LiveRfRows.Cell("4G", true, "1", null, rsrp = -10, rsrq = 99, sinr = 80, rssi = null)
        assertNull(LiveRfRows.primaryDbm(bad))
        assertTrue(LiveRfRows.toRecords(fix, listOf(bad), "t", 1).isEmpty())
        val partial = bad.copy(rsrp = -100)
        val o = LiveRfRows.toRecords(fix, listOf(partial), "t", 1)[0]
        assertFalse(o.has("rsrqDb"))
        assertFalse(o.has("sinrDb"))
    }

    @Test fun sinyalLemahDitandaiWatchBukanOffline() {
        assertEquals("online", LiveRfRows.statusFor(-105))
        assertEquals("watch", LiveRfRows.statusFor(-106))
        assertEquals("watch", LiveRfRows.statusFor(-130))
    }

    @Test fun jsonDiparseKembaliDanIdUnikPerSel() {
        val nr = LiveRfRows.Cell("5G", true, "77", "510-10", rsrp = -90)
        val json = LiveRfRows.toJsonArray(LiveRfRows.toRecords(fix, listOf(lte, nr), "t", 3))
        val arr = JSONArray(json)
        assertEquals(2, arr.length())
        assertTrue(arr.getJSONObject(0).getString("id") != arr.getJSONObject(1).getString("id"))
    }

    @Test fun pengirimanDibatasiLajuDanJarak() {
        val key = LiveRfRows.cellKey(listOf(lte))
        assertTrue(LiveRfRows.shouldPush(null, null, fix, key))
        // terlalu cepat
        assertFalse(LiveRfRows.shouldPush(fix, key, fix.copy(atMs = fix.atMs + 3_000, lat = fix.lat + 0.01), key))
        // cukup lama tapi belum pindah
        assertFalse(LiveRfRows.shouldPush(fix, key, fix.copy(atMs = fix.atMs + 10_000), key))
        // pindah > 20 m (0.001 derajat sekitar 111 m)
        assertTrue(LiveRfRows.shouldPush(fix, key, fix.copy(atMs = fix.atMs + 10_000, lat = fix.lat + 0.001), key))
        // sel berganti
        assertTrue(LiveRfRows.shouldPush(fix, key, fix.copy(atMs = fix.atMs + 10_000), "4G:999"))
        // diam lama tetap dikirim satu titik
        assertTrue(LiveRfRows.shouldPush(fix, key, fix.copy(atMs = fix.atMs + 31_000), key))
    }

    @Test fun jarakHaversineMasukAkal() {
        val d = LiveRfRows.distanceM(-5.0, 119.0, -5.001, 119.0)
        assertTrue(d in 105.0..117.0)
    }

    @Test fun medianGanjilGenapDanKosong() {
        assertEquals(-90, LiveRfRows.median(listOf(-90, -80, -100)))
        assertEquals(2, LiveRfRows.median(listOf(3, 1)))
        assertEquals(-95, LiveRfRows.median(listOf(-96, -95, -94, -120)))
        assertNull(LiveRfRows.median(emptyList()))
    }

    @Test fun pembacaanBasiDibuangTapiUmurTakDiketahuiDiterima() {
        assertTrue(LiveRfRows.isFresh(null))
        assertTrue(LiveRfRows.isFresh(0L))
        assertTrue(LiveRfRows.isFresh(5_000L))
        assertFalse(LiveRfRows.isFresh(5_001L))
    }

    @Test fun medianMenekanLonjakanSesaat() {
        fun lteAt(rsrp: Int) = lte.copy(rsrp = rsrp, rssi = null)
        val merged = LiveRfRows.aggregate(
            listOf(listOf(lteAt(-95)), listOf(lteAt(-96)), listOf(lteAt(-94)), listOf(lteAt(-120))),
        )
        assertEquals(1, merged.size)
        assertEquals(-95, merged[0].rsrp)
        assertEquals(4, merged[0].samples)
        assertEquals(26, merged[0].spreadDb)
        val o = LiveRfRows.toRecords(fix, merged, "t", 1)[0]
        assertEquals(-95, o.getInt("rsrpDbm"))
        assertTrue(o.getString("notes").contains("median dari 4 pembacaan"))
        assertTrue(o.getString("notes").contains("sebaran 26 dB"))
        assertTrue(o.getString("notes").contains("akurasi ±12 m"))
    }

    @Test fun selYangHanyaMunculSebentarDibuang() {
        val passer = lte.copy(cellId = "999")
        val merged = LiveRfRows.aggregate(
            listOf(listOf(lte, passer), listOf(lte), listOf(lte, passer), listOf(lte)),
        )
        // 4 pembacaan: sel harus muncul minimal 2 kali. 'passer' muncul 2 kali, jadi tetap ada.
        assertEquals(2, merged.size)
        val onlyOnce = LiveRfRows.aggregate(listOf(listOf(lte, passer), listOf(lte), listOf(lte), listOf(lte)))
        assertEquals(1, onlyOnce.size)
        assertEquals("12345678", onlyOnce[0].cellId)
    }

    @Test fun agregatKosongDanSatuPembacaan() {
        assertTrue(LiveRfRows.aggregate(emptyList()).isEmpty())
        val one = LiveRfRows.aggregate(listOf(listOf(lte)))
        assertEquals(1, one.size)
        assertNull(one[0].spreadDb)
        assertFalse(LiveRfRows.toRecords(fix, one, "t", 1)[0].getString("notes").contains("median"))
    }

    // ---- Ketahanan: umur posisi, kecepatan, alasan penolakan, hitungan sesi, petunjuk macet ----

    @Test fun posisiBasiDibuang() {
        assertEquals(LiveRfRows.Reject.STALE, LiveRfRows.rejectReason(fix.copy(ageMs = 10_001L)))
        assertNull(LiveRfRows.rejectReason(fix.copy(ageMs = 10_000L)))
        assertNull(LiveRfRows.rejectReason(fix.copy(ageMs = null)))
    }

    @Test fun posisiSaatMelajuKencangDibuang() {
        assertEquals(LiveRfRows.Reject.SPEED, LiveRfRows.rejectReason(fix.copy(speedMps = 20.1f)))
        assertNull(LiveRfRows.rejectReason(fix.copy(speedMps = 20f)))
        assertNull(LiveRfRows.rejectReason(fix.copy(speedMps = null)))
        assertTrue(LiveRfRows.toRecords(fix.copy(speedMps = 30f), listOf(lte), "t", 1).isEmpty())
    }

    @Test fun alasanPenolakanDiurutkanDariYangPalingAwal() {
        assertEquals(LiveRfRows.Reject.MOCK, LiveRfRows.rejectReason(fix.copy(mock = true, accuracyM = 500f)))
        assertEquals(LiveRfRows.Reject.INVALID, LiveRfRows.rejectReason(fix.copy(lat = 0.0, lon = 0.0, accuracyM = 500f)))
        assertEquals(LiveRfRows.Reject.ACCURACY, LiveRfRows.rejectReason(fix.copy(accuracyM = 31f, ageMs = 99_999L)))
        assertNull(LiveRfRows.rejectReason(fix))
    }

    @Test fun statsMenghitungTitikDanPenolakan() {
        val st = LiveRfRows.Stats()
        st.reject(LiveRfRows.Reject.ACCURACY)
        st.reject(LiveRfRows.Reject.ACCURACY)
        st.reject(LiveRfRows.Reject.SPEED)
        assertEquals(2, st.rejectedCount(LiveRfRows.Reject.ACCURACY))
        assertEquals(3, st.totalRejected())
        st.accept(LiveRfRows.toRecords(fix, listOf(lte), "t", 1))
        assertEquals(1, st.accepted)
        assertEquals("4G", st.lastTech)
        assertEquals(-95, st.lastDbm)
        assertEquals("12345678", st.lastCellId)
        st.accept(emptyList())
        assertEquals(1, st.accepted)
        st.reset()
        assertEquals(0, st.accepted)
        assertEquals(0, st.totalRejected())
        assertNull(st.lastDbm)
    }

    @Test fun barisRingkasanMengikutiKeadaan() {
        val st = LiveRfRows.Stats()
        assertEquals("Menunggu GPS dan sinyal sel…", LiveRfRows.summaryLine(st))
        st.reject(LiveRfRows.Reject.STALE)
        assertEquals("0 titik · 1 posisi ditolak", LiveRfRows.summaryLine(st))
        st.accept(LiveRfRows.toRecords(fix, listOf(lte), "t", 1))
        assertEquals("1 titik · 4G -95 dBm · sel 12345678 · 1 ditolak", LiveRfRows.summaryLine(st))
    }

    @Test fun petunjukMacetHanyaSetelahWaktuDanTanpaTitik() {
        val st = LiveRfRows.Stats()
        assertNull(LiveRfRows.stallHint(44_999L, st, gotAnyPosition = false))
        assertTrue(LiveRfRows.stallHint(45_000L, st, gotAnyPosition = false)!!.contains("GPS"))
        st.accept(LiveRfRows.toRecords(fix, listOf(lte), "t", 1))
        assertNull(LiveRfRows.stallHint(120_000L, st, gotAnyPosition = true))
    }

    @Test fun petunjukMacetMenyebutAlasanTerbanyak() {
        val st = LiveRfRows.Stats()
        repeat(3) { st.reject(LiveRfRows.Reject.ACCURACY) }
        st.reject(LiveRfRows.Reject.SPEED)
        assertTrue(LiveRfRows.stallHint(60_000L, st, true)!!.contains("akurat"))
        val fast = LiveRfRows.Stats()
        repeat(2) { fast.reject(LiveRfRows.Reject.SPEED) }
        assertTrue(LiveRfRows.stallHint(60_000L, fast, true)!!.contains("km/jam"))
        // Posisi ada dan tidak ada yang ditolak: masalahnya di modem.
        assertTrue(LiveRfRows.stallHint(60_000L, LiveRfRows.Stats(), true)!!.contains("modem"))
    }
}
