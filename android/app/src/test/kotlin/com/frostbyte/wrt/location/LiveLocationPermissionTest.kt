package com.frostbyte.wrt.location

import com.frostbyte.wrt.location.LiveLocationPermission.State
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LiveLocationPermissionTest {
    @Test fun statusTanpaMeminta() {
        assertEquals(State.GRANTED, LiveLocationPermission.status(fine = true, coarse = true))
        assertEquals(State.APPROXIMATE_ONLY, LiveLocationPermission.status(fine = false, coarse = true))
        assertEquals(State.DENIED, LiveLocationPermission.status(fine = false, coarse = false))
    }

    @Test fun hasilSetelahDialog() {
        assertEquals(State.GRANTED, LiveLocationPermission.afterRequest(true, true, false))
        assertEquals(State.APPROXIMATE_ONLY, LiveLocationPermission.afterRequest(false, true, false))
        assertEquals(State.DENIED, LiveLocationPermission.afterRequest(false, false, true))
        assertEquals(State.BLOCKED, LiveLocationPermission.afterRequest(false, false, false))
    }

    @Test fun hanyaIzinPresisiBolehMengukur() {
        assertTrue(LiveLocationPermission.canMeasure(State.GRANTED))
        assertFalse(LiveLocationPermission.canMeasure(State.APPROXIMATE_ONLY))
        assertFalse(LiveLocationPermission.canMeasure(State.DENIED))
        assertFalse(LiveLocationPermission.canMeasure(State.BLOCKED))
    }

    @Test fun bentukPetaUntukFlutter() {
        val m = LiveLocationPermission.toMap(State.APPROXIMATE_ONLY, fine = false, coarse = true)
        assertEquals("approximate", m["state"])
        assertEquals(false, m["fine"])
        assertEquals(true, m["coarse"])
    }
}
