package com.frostbyte.identityshield.profiles

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ProfileSanitizationTest {
    @Test
    fun clampsExtremeNumericValuesAndBoundsFreeText() {
        val normalized = Profile(
            name = "N".repeat(80),
            userAgent = "U".repeat(900),
            platform = "P".repeat(100),
            screenWidth = -50,
            screenHeight = 50000,
            cores = 0,
            memoryGb = 1000
        ).sanitized()

        assertEquals(40, normalized.name.length)
        assertEquals(512, normalized.userAgent.length)
        assertEquals(64, normalized.platform.length)
        assertEquals(240, normalized.screenWidth)
        assertEquals(16384, normalized.screenHeight)
        assertEquals(1, normalized.cores)
        assertEquals(128, normalized.memoryGb)
    }

    @Test
    fun fallsBackFromInvalidLocaleAndTimezone() {
        val normalized = Profile(language = "///", timezone = "not/a-timezone").sanitized()
        assertEquals("id-ID", normalized.language)
        assertEquals("Asia/Jakarta", normalized.timezone)
    }

    @Test
    fun keepsInvalidProxyVisibleSoBrowserCanFailClosed() {
        val normalized = Profile(proxy = "not a proxy").sanitized()
        assertTrue(normalized.proxy.isNotBlank())
        assertEquals("not a proxy", normalized.proxy)
    }

    @Test
    fun defaultProfileIsSafeToRestore() {
        val defaults = Profile().sanitized()
        assertEquals("Default", defaults.name)
        assertEquals("", defaults.userAgent)
        assertEquals("", defaults.proxy)
        assertTrue(defaults.blockWebRtc)
    }
}
