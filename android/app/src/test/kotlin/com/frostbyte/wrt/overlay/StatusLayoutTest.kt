package com.frostbyte.wrt.overlay

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Warna kondisi, grafik mini, bagian lipat, dan mode partikel kolom W-Enggine. */
class StatusLayoutTest {
    // ---- Nada warna ----
    @Test fun cpuToneThresholds() {
        assertEquals(Tone.NORMAL, StatusTone.cpu(null))
        assertEquals(Tone.NORMAL, StatusTone.cpu(0))
        assertEquals(Tone.NORMAL, StatusTone.cpu(59))
        assertEquals(Tone.WARN, StatusTone.cpu(60))
        assertEquals(Tone.WARN, StatusTone.cpu(84))
        assertEquals(Tone.BAD, StatusTone.cpu(85))
        assertEquals(Tone.BAD, StatusTone.cpu(100))
    }

    @Test fun wifiToneOnlyForOnlineWifi() {
        assertEquals(Tone.BAD, StatusTone.wifi(true, "Wi-Fi", 1))
        assertEquals(Tone.WARN, StatusTone.wifi(true, "Wi-Fi", 2))
        assertEquals(Tone.GOOD, StatusTone.wifi(true, "Wi-Fi", 3))
        assertEquals(Tone.GOOD, StatusTone.wifi(true, "wi-fi", 4))
        assertEquals(Tone.NORMAL, StatusTone.wifi(true, "Wi-Fi", -1))
        assertEquals(Tone.NORMAL, StatusTone.wifi(false, "Wi-Fi", 1))
        assertEquals(Tone.NORMAL, StatusTone.wifi(true, "Seluler", 1))
    }

    @Test fun proxyAndColorMapping() {
        assertEquals(Tone.GOOD, StatusTone.proxy(true))
        assertEquals(Tone.NORMAL, StatusTone.proxy(false))
        for (p in listOf(OverlayTheme.DARK_ENGINE, OverlayTheme.LIGHT_ENGINE)) {
            assertEquals(p.good, StatusTone.color(Tone.GOOD, p))
            assertEquals(p.amber, StatusTone.color(Tone.WARN, p))
            assertEquals(p.red, StatusTone.color(Tone.BAD, p))
            assertEquals(p.primary, StatusTone.color(Tone.NORMAL, p))
        }
    }

    // ---- Riwayat kecepatan ----
    @Test fun historyKeepsLastCapacityOldestFirst() {
        val h = RateHistory(3)
        for (v in 1L..5L) h.add(v)
        assertEquals(3, h.size)
        assertArrayEquals(longArrayOf(3, 4, 5), h.values())
        h.clear()
        assertEquals(0, h.size)
        assertEquals(0, h.values().size)
    }

    @Test fun historyBeforeFullAndNegativeValues() {
        val h = RateHistory(5)
        h.add(10); h.add(-4)
        assertArrayEquals(longArrayOf(10, 0), h.values())
    }

    @Test fun normalizedUsesFloorSoNoiseStaysLow() {
        val h = RateHistory(4)
        h.add(100); h.add(200)
        val n = h.normalized(floorBps = 8 * 1024L)
        assertTrue(n.all { it in 0f..0.05f })
        val big = RateHistory(4)
        big.add(0); big.add(1_000_000); big.add(500_000)
        val b = big.normalized()
        assertEquals(1f, b[1], 1e-6f)
        assertEquals(0.5f, b[2], 1e-6f)
    }

    // ---- Bagian lipat ----
    @Test fun sectionsToggleAndPersist() {
        var csv = ""
        assertFalse(Sections.isCollapsed(csv, Sections.NET))
        csv = Sections.toggle(csv, Sections.SERVER)
        assertEquals("server", csv)
        csv = Sections.toggle(csv, Sections.NET)
        assertEquals("net,server", csv)          // urutan tetap, bukan urutan klik
        assertTrue(Sections.isCollapsed(csv, Sections.NET))
        csv = Sections.toggle(csv, Sections.SERVER)
        assertEquals("net", csv)
        csv = Sections.toggle(csv, Sections.NET)
        assertEquals("", csv)
    }

    @Test fun speedSectionIsPersistedInFixedOrder() {
        var csv = Sections.toggle("", Sections.SPEED)
        assertEquals("speed", csv)
        csv = Sections.toggle(csv, Sections.NET)
        assertEquals("net,speed", csv)
        assertTrue(Sections.isCollapsed(csv, Sections.SPEED))
    }

    @Test fun sectionsIgnoreUnknownIdsAndNull() {
        assertEquals(emptySet<String>(), Sections.parse(null))
        assertEquals(setOf("net"), Sections.parse(" net ,bogus,,"))
        assertEquals("net", Sections.toggle("net", "bogus"))
    }

    // ---- Mode partikel ----
    @Test fun particleModeNormalizesToFull() {
        assertEquals(ParticleMode.FULL, ParticleMode.normalize(null))
        assertEquals(ParticleMode.FULL, ParticleMode.normalize(""))
        assertEquals(ParticleMode.FULL, ParticleMode.normalize("neon"))
        for (m in ParticleMode.MODES) assertEquals(m, ParticleMode.normalize(m))
        for (m in ParticleMode.MODES) {
            assertTrue(ParticleMode.label(m).isNotBlank())
            assertTrue(ParticleMode.describe(m).isNotBlank())
        }
    }

    @Test fun particleProfileFollowsModeBatteryAndMotion() {
        val full = ParticleMode.profile(ParticleMode.FULL, powerSave = false, reducedMotion = false)
        val saver = ParticleMode.profile(ParticleMode.SAVER, powerSave = false, reducedMotion = false)
        assertTrue(full.draw && full.animated)
        assertTrue(saver.draw && saver.animated)
        assertTrue(saver.ambient < full.ambient && saver.orbits < full.orbits && saver.frameMs > full.frameMs)
        // Mati, atau penghemat baterai menyala: tidak menggambar sama sekali.
        assertFalse(ParticleMode.profile(ParticleMode.OFF, false, false).draw)
        assertFalse(ParticleMode.profile(ParticleMode.FULL, powerSave = true, reducedMotion = false).draw)
        assertFalse(ParticleMode.profile(ParticleMode.SAVER, powerSave = true, reducedMotion = false).draw)
        // "Hapus animasi": gambar tampil tetapi diam.
        val still = ParticleMode.profile(ParticleMode.FULL, powerSave = false, reducedMotion = true)
        assertTrue(still.draw)
        assertFalse(still.animated)
    }
}
