package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Hitungan SQM murni: tanpa router dan tanpa jaringan. */
class RouterQosTest {
    @Test fun parseMbps_menerimaKomaDanTitik() {
        assertEquals(50.0, QosPlan.parseMbps("50")!!, 0.0)
        assertEquals(12.5, QosPlan.parseMbps(" 12,5 ")!!, 0.0)
    }

    @Test fun parseMbps_menolakNilaiTidakMasuk() {
        assertNull(QosPlan.parseMbps(""))
        assertNull(QosPlan.parseMbps("0"))
        assertNull(QosPlan.parseMbps("-5"))
        assertNull(QosPlan.parseMbps("abc"))
        assertNull(QosPlan.parseMbps("20000"))
    }

    @Test fun shapedKbps_dipotongSepuluhPersen() {
        assertEquals(45_000, QosPlan.shapedKbps(50.0))
        assertEquals(1, QosPlan.shapedKbps(0.0001))
    }

    @Test fun validIface_hanyaNamaPerangkatAman() {
        assertTrue(QosPlan.validIface("eth1"))
        assertTrue(QosPlan.validIface("br-lan"))
        assertFalse(QosPlan.validIface(""))
        assertFalse(QosPlan.validIface("eth0; reboot"))
    }

    @Test fun sqmValues_isiBenar() {
        val v = QosPlan.sqmValues("eth1", 100.0, 20.0)
        assertEquals("1", v["enabled"])
        assertEquals("eth1", v["interface"])
        assertEquals("90000", v["download"])
        assertEquals("18000", v["upload"])
        assertEquals("cake", v["qdisc"])
    }
}
