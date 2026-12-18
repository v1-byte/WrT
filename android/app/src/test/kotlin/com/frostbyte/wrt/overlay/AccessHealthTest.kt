package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AccessHealthTest {
    @Test fun stateFollowsConnectionThenRegistration() {
        assertEquals(AccessHealth.State.CONNECTED, AccessHealth.state(connected = true, listedInSettings = true))
        assertEquals(AccessHealth.State.CONNECTED, AccessHealth.state(connected = true, listedInSettings = false))
        assertEquals(AccessHealth.State.STALE, AccessHealth.state(connected = false, listedInSettings = true))
        assertEquals(AccessHealth.State.OFF, AccessHealth.state(connected = false, listedInSettings = false))
    }

    @Test fun onlyStaleStateIsWorthWaitingFor() {
        assertEquals(AccessHealth.RECONNECT_WAIT_MS, AccessHealth.waitMs(AccessHealth.State.STALE))
        assertEquals(0L, AccessHealth.waitMs(AccessHealth.State.OFF))
        assertEquals(0L, AccessHealth.waitMs(AccessHealth.State.CONNECTED))
    }

    @Test fun reviveNeedsPermissionAndRespectsGapAndCap() {
        val now = 1_000_000L
        assertFalse(AccessHealth.canRevive(false, now, 0L, 0))
        assertTrue(AccessHealth.canRevive(true, now, 0L, 0))
        assertFalse(AccessHealth.canRevive(true, now, now - 1000, 1))
        assertTrue(AccessHealth.canRevive(true, now, now - AccessHealth.REVIVE_MIN_GAP_MS, 1))
        assertFalse(AccessHealth.canRevive(true, now, 0L, AccessHealth.MAX_REVIVES_PER_RUN))
    }

    @Test fun messagesDifferByStateAndStartWithLockSoThePanelShowsFixButtons() {
        val off = AccessHealth.message(AccessHealth.State.OFF)
        val stale = AccessHealth.message(AccessHealth.State.STALE)
        assertTrue(off.startsWith("🔒"))
        assertTrue(stale.startsWith("🔒"))
        assertTrue(off.contains("belum aktif"))
        assertTrue(stale.contains("terputus"))
        assertTrue(stale.contains("baterai"))
        assertEquals("", AccessHealth.message(AccessHealth.State.CONNECTED))
    }
}
