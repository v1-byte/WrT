package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class EdgeDockTest {
    @Test fun posisiTetapDiTengahTinggiLayar() {
        // Layar 2000 px, kotak 100 px: bagian atas kotak di 950 px, jadi kotak tepat di tengah.
        assertEquals(950, EdgeDock.fixedY(2000, 100))
    }

    @Test fun mengikutiTinggiLayarSaatDiputar() {
        assertEquals(850, EdgeDock.fixedY(1800, 100))
        assertEquals(350, EdgeDock.fixedY(800, 100))
        // Tinggi yang sama selalu menghasilkan posisi yang sama (tidak bergantung pada riwayat seretan).
        assertEquals(EdgeDock.fixedY(1800, 100), EdgeDock.fixedY(1800, 100))
    }

    @Test fun tetapDiDalamLayar() {
        assertEquals(0, EdgeDock.clampY(-5, 800, 100))
        assertEquals(700, EdgeDock.clampY(999, 800, 100))
        // Layar lebih pendek dari kotak: tetap di 0, tidak negatif.
        assertEquals(0, EdgeDock.fixedY(80, 100))
    }

    @Test fun ukuranKotakMasukAkal() {
        assertTrue(EdgeDock.SIZE_DP in 32..48)
        assertTrue(EdgeDock.PAD_DP * 2 < EdgeDock.SIZE_DP)
        assertTrue(EdgeDock.FIXED_Y_FRACTION in 0f..1f)
    }
}
