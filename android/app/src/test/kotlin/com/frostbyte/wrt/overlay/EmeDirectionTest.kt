package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.log10
import kotlin.math.roundToInt

class EmeDirectionTest {
    private val lat0 = -5.1400
    private val lon0 = 119.4300
    private val mLon = 111_320.0 * cos(Math.toRadians(lat0))

    private fun at(xM: Double, yM: Double) = (lat0 + yM / 111_320.0) to (lon0 + xM / mLon)

    private fun rssiAt(xM: Double, yM: Double, apX: Double, apY: Double): Int {
        val d = maxOf(1.0, hypot(xM - apX, yM - apY))
        return (EmeDirection.REF_RSSI_1M - 10.0 * EmeDirection.PATH_LOSS_N * log10(d)).roundToInt()
    }

    private fun walk(path: List<Pair<Double, Double>>, apX: Double, apY: Double): List<EmeDirection.Sample> =
        path.map { (x, y) ->
            val (la, lo) = at(x, y)
            EmeDirection.Sample(rssiAt(x, y, apX, apY), 0.0, la, lo)
        }

    private fun angleErr(a: Double, b: Double) = abs(EmeDirection.diff180(a, b))

    // ---- Sudut ----

    @Test fun norm360AndDiff180() {
        assertEquals(350.0, EmeDirection.norm360(-10.0), 1e-9)
        assertEquals(10.0, EmeDirection.norm360(370.0), 1e-9)
        assertEquals(-20.0, EmeDirection.diff180(350.0, 10.0), 1e-9)
        assertEquals(20.0, EmeDirection.diff180(10.0, 350.0), 1e-9)
    }

    @Test fun bearingNorthAndEast() {
        assertEquals(0.0, EmeDirection.bearingDeg(0.0, 0.0, 1.0, 0.0), 1e-6)
        assertEquals(90.0, EmeDirection.bearingDeg(0.0, 0.0, 0.0, 1.0), 1e-6)
        assertEquals(180.0, EmeDirection.bearingDeg(1.0, 0.0, 0.0, 0.0), 1e-6)
    }

    @Test fun smoothAngleCrossesNorthTheShortWay() {
        val r = EmeDirection.smoothAngle(350.0, 10.0, 0.5)
        assertEquals(0.0, angleErr(r, 0.0), 1e-9)
        assertEquals(42.0, EmeDirection.smoothAngle(null, 42.0, 0.5), 1e-9)
    }

    @Test fun compassNames() {
        assertEquals("U", EmeDirection.compassName(0.0))
        assertEquals("T", EmeDirection.compassName(90.0))
        assertEquals("TG", EmeDirection.compassName(135.0))
        assertEquals("U", EmeDirection.compassName(359.0))
    }

    @Test fun projectRoundTripsBearing() {
        val (la, lo) = EmeDirection.project(lat0, lon0, 137.0, 50.0)
        assertEquals(137.0, EmeDirection.bearingDeg(lat0, lon0, la, lo), 0.5)
        assertEquals(50.0, EmeDirection.distanceM(lat0, lon0, la, lo), 0.5)
    }

    // ---- Jarak kasar ----

    @Test fun roughDistanceFollowsModel() {
        assertEquals(1.0, EmeDirection.roughDistanceM(-40), 1e-6)
        assertEquals(10.0, EmeDirection.roughDistanceM(-67), 1e-6)
        assertTrue(EmeDirection.roughDistanceM(-80) > EmeDirection.roughDistanceM(-60))
        assertTrue(EmeDirection.roughDistanceM(-120) <= 500.0)
    }

    // ---- Sapuan ----

    /** Model tubuh menghalangi: paling kuat saat HP menghadap [truth], selisih puncak ke lembah sekitar 9 dB. */
    private fun sweepSamples(truth: Double, count: Int = 72): List<EmeDirection.Sample> =
        (0 until count).map { i ->
            val h = i * 360.0 / count
            val rssi = (-55 + 4.5 * cos(Math.toRadians(h - truth))).roundToInt()
            EmeDirection.Sample(rssi, h)
        }

    @Test fun sweepFindsFacingDirection() {
        for (truth in listOf(0.0, 45.0, 137.0, 200.0, 310.0)) {
            val s = EmeDirection.sweep(sweepSamples(truth))
            assertNotNull("truth $truth", s.bearingDeg)
            assertTrue("truth $truth got ${s.bearingDeg}", angleErr(s.bearingDeg!!, truth) < 10.0)
            assertEquals(EmeDirection.Confidence.MEDIUM, s.confidence)
        }
    }

    @Test fun sweepNeverClaimsHighConfidence() {
        val s = EmeDirection.sweep(sweepSamples(90.0))
        assertTrue(s.confidence == EmeDirection.Confidence.MEDIUM || s.confidence == EmeDirection.Confidence.LOW)
    }

    @Test fun sweepFlatSignalGivesNoDirection() {
        val flat = (0 until 72).map { EmeDirection.Sample(-60, it * 5.0) }
        val s = EmeDirection.sweep(flat)
        assertNull(s.bearingDeg)
        assertEquals(EmeDirection.Confidence.NONE, s.confidence)
    }

    @Test fun sweepNeedsFullTurn() {
        // Hanya 0..90 derajat: 4 sektor terisi saja.
        val part = (0 until 40).map { EmeDirection.Sample(-50 - it % 5, it * 2.25) }
        val s = EmeDirection.sweep(part)
        assertNull(s.bearingDeg)
        assertEquals(EmeDirection.Confidence.NONE, s.confidence)
        assertTrue(s.coveredBins < EmeDirection.MIN_SWEEP_BINS)
    }

    @Test fun sweepNeedsEnoughSamples() {
        val s = EmeDirection.sweep(sweepSamples(10.0, count = 12))
        assertNull(s.bearingDeg)
    }

    @Test fun sweepBinsAreAveragedInPowerNotDb() {
        // Satu sektor dengan -40 dan -80 dBm: rata-rata daya mendekati -43 dBm, bukan -60 dBm.
        val samples = ArrayList<EmeDirection.Sample>()
        for (i in 0 until 12) {
            val h = i * 30.0
            samples.add(EmeDirection.Sample(if (i == 0) -40 else -70, h))
            samples.add(EmeDirection.Sample(if (i == 0) -80 else -70, h))
        }
        val s = EmeDirection.sweep(samples)
        assertTrue(s.binDbm[0] > -45.0 && s.binDbm[0] < -42.0)
    }

    @Test fun sweepSourceUsesBearingAndRoughDistance() {
        val sw = EmeDirection.sweep(sweepSamples(90.0))
        val src = EmeDirection.sourceFromSweep(sw, lat0, lon0, -67)!!
        assertEquals(EmeDirection.Confidence.LOW, src.confidence)
        val b = EmeDirection.bearingDeg(lat0, lon0, src.lat, src.lon)
        assertTrue(angleErr(b, 90.0) < 10.0)
        assertEquals(10.0, EmeDirection.distanceM(lat0, lon0, src.lat, src.lon), 1.0)
    }

    // ---- Jalan ----

    @Test fun locateFindsSourceFromBentPath() {
        // Jalan membentuk huruf L: 30 m ke timur lalu 30 m ke utara. Sumber di (20, 25).
        val path = (0..19).map { it * 1.5 to 0.0 } + (1..20).map { 30.0 to it * 1.5 }
        val src = EmeDirection.locate(walk(path, 20.0, 25.0))
        assertNotNull(src)
        val (la, lo) = at(20.0, 25.0)
        assertTrue(EmeDirection.distanceM(la, lo, src!!.lat, src.lon) < 6.0)
        assertEquals(EmeDirection.Confidence.MEDIUM, src.confidence)
    }

    @Test fun locateStraightPathIsLowConfidence() {
        // Jalur lurus: sumber bisa di dua sisi jalur (cermin), jadi tidak boleh "sedang".
        val path = (0..29).map { it * 1.5 to 0.0 }
        val src = EmeDirection.locate(walk(path, 30.0, 20.0))
        assertNotNull(src)
        assertEquals(EmeDirection.Confidence.LOW, src!!.confidence)
        assertTrue(src.note.contains("lurus"))
    }

    @Test fun locateNeedsEnoughPoints() {
        val few = walk((0 until 4).map { it * 5.0 to 0.0 }, 20.0, 20.0)
        assertNull(EmeDirection.locate(few))
        assertNotNull(EmeDirection.whyNot(few))
    }

    @Test fun locateRejectsClusteredPoints() {
        val tight = walk((0 until 12).map { (it % 3) * 0.5 to (it / 3) * 0.5 }, 20.0, 20.0)
        assertNull(EmeDirection.locate(tight))
        assertTrue(EmeDirection.whyNot(tight)!!.contains("berdekatan"))
    }

    @Test fun locateRejectsFlatSignal() {
        val path = (0..14).map { it * 2.0 to 0.0 }
        val flat = path.map { (x, y) ->
            val (la, lo) = at(x, y)
            EmeDirection.Sample(-60, 0.0, la, lo)
        }
        assertNull(EmeDirection.locate(flat))
        assertTrue(EmeDirection.whyNot(flat)!!.contains("hampir sama"))
    }

    @Test fun locateIgnoresSamplesWithoutPosition() {
        val noPos = (0 until 20).map { EmeDirection.Sample(-60 - it, 0.0) }
        assertNull(EmeDirection.locate(noPos))
    }

    // ---- Simpul peta ----

    @Test fun sourceNodeIsAccessPointWithStablePrefixedId() {
        val src = EmeDirection.Source(lat0, lon0, 8.0, EmeDirection.Confidence.LOW, 2.0, "catatan")
        val n = EmeDirection.sourceNode("AA:BB:CC:DD:EE:FF", "Rumah", 2437, -55, src, "2026-12-18T00:00:00Z")
        assertEquals("est-site-wifi-aabbccddeeff", n.getString("id"))
        assertEquals("access-point", n.getString("kind"))
        assertEquals(lat0, n.getDouble("lat"), 1e-9)
        assertEquals(2437, n.getInt("frequencyMHz"))
        assertTrue(n.getString("notes").contains("PERKIRAAN KASAR"))
        assertTrue(n.getString("id").startsWith(EmeDirection.SOURCE_ID_PREFIX))
    }

    @Test fun sourceNodeHandlesHiddenSsid() {
        val src = EmeDirection.Source(lat0, lon0, 8.0, EmeDirection.Confidence.LOW, 2.0, "x")
        val n = EmeDirection.sourceNode("aa:bb:cc:dd:ee:ff", "", null, null, src, "2026-12-18T00:00:00Z")
        assertTrue(n.getString("name").contains("tersembunyi"))
        assertEquals(2437, n.getInt("frequencyMHz"))
    }
}
