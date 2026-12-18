package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FgsModeTest {
    @Test fun androidLamaTanpaTipe() {
        assertNull(FgsMode.typeFor(28, false))
        assertNull(FgsMode.typeFor(28, true))
        assertNull(FgsMode.typeFor(23, true))
    }

    @Test fun android10Sampai13HanyaNaikSaatMengukur() {
        assertNull(FgsMode.typeFor(29, false))
        assertNull(FgsMode.typeFor(33, false))
        assertEquals(FgsMode.TYPE_LOCATION, FgsMode.typeFor(29, true))
        assertEquals(FgsMode.TYPE_LOCATION, FgsMode.typeFor(33, true))
    }

    @Test fun android14TidakPernahMemasangLokasiTanpaPengukuran() {
        // Memasang tipe lokasi tanpa izin lokasi melempar SecurityException di Android 14+.
        assertEquals(FgsMode.TYPE_SPECIAL_USE, FgsMode.typeFor(34, false))
        assertEquals(FgsMode.TYPE_SPECIAL_USE or FgsMode.TYPE_LOCATION, FgsMode.typeFor(34, true))
        assertEquals(FgsMode.TYPE_SPECIAL_USE or FgsMode.TYPE_LOCATION, FgsMode.typeFor(36, true))
    }

    @Test fun nilaiKonstantaSamaDenganAndroid() {
        assertEquals(8, FgsMode.TYPE_LOCATION)
        assertEquals(1073741824, FgsMode.TYPE_SPECIAL_USE)
    }

    @Test fun teksNotifikasiMengikutiKeadaan() {
        assertEquals("W Engine aktif", FgsMode.notificationText(false))
        assertTrue(FgsMode.notificationText(true).contains("lokasi"))
    }
}
