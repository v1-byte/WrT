package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

/** Teks dan hitungan status W-Enggine: nama Wi-Fi, CPU, server, Linux. */
class SystemStatusTest {
    @Test fun ssidStripsQuotesAndRejectsUnknown() {
        assertEquals("Rumah", Fmt.ssid("\"Rumah\""))
        assertEquals("Kantor 5G", Fmt.ssid("  \"Kantor 5G\" "))
        assertNull(Fmt.ssid("<unknown ssid>"))
        assertNull(Fmt.ssid("\"<unknown ssid>\""))
        assertNull(Fmt.ssid(""))
        assertNull(Fmt.ssid(null))
        assertNull(Fmt.ssid("0x"))
    }

    @Test fun bandFromFrequency() {
        assertEquals("2,4 GHz", Fmt.band(2437))
        assertEquals("5 GHz", Fmt.band(5180))
        assertEquals("6 GHz", Fmt.band(6115))
        assertNull(Fmt.band(0))
    }

    @Test fun cpuPercentFromTwoReadings() {
        val a = Fmt.parseCpuStat("cpu  100 0 100 700 100 0 0 0 0 0\ncpu0 1 2 3")
        val b = Fmt.parseCpuStat("cpu  200 0 200 800 100 0 0 0 0 0\n")
        assertNotNull(a); assertNotNull(b)
        // selisih total 300, selisih idle 100 -> 200/300 = 66%
        assertEquals(66, Fmt.cpuPercent(a, b))
    }

    @Test fun cpuPercentNeedsTwoValidReadings() {
        val a = Fmt.parseCpuStat("cpu  1 1 1 1")
        assertNull(Fmt.cpuPercent(null, a))
        assertNull(Fmt.cpuPercent(a, a))
        assertNull(Fmt.parseCpuStat(""))
        assertNull(Fmt.parseCpuStat("cpu  1 2"))
        assertNull(Fmt.parseCpuStat("intr 1 2 3 4 5"))
    }

    @Test fun cpuPercentIsClamped() {
        val a = longArrayOf(100, 50)
        assertEquals(100, Fmt.cpuPercent(a, longArrayOf(200, 50)))
        assertEquals(0, Fmt.cpuPercent(a, longArrayOf(200, 150)))
        assertNull(Fmt.cpuPercent(a, longArrayOf(200, 10)))
    }

    @Test fun frequencyUsesCommaAndGhz() {
        assertEquals("1,80 GHz", Fmt.ghz(1_800_000))
        assertEquals("2,84 GHz", Fmt.ghz(2_840_000))
    }

    @Test fun kernelKeepsVersionOnly() {
        assertEquals("5.10.43", Fmt.kernel("5.10.43-android12-9-00001-gabc"))
        assertEquals("6.1", Fmt.kernel("6.1"))
        assertEquals("Tidak diketahui", Fmt.kernel(null))
        assertEquals("custom", Fmt.kernel("custom"))
    }

    @Test fun androidAndListText() {
        assertEquals("13 · API 33", Fmt.androidLine("13", 33))
        assertEquals("? · API 30", Fmt.androidLine(null, 30))
        assertEquals("—", Fmt.list(emptyList()))
        assertEquals("1.1.1.1, 8.8.8.8", Fmt.list(listOf("1.1.1.1", "8.8.8.8")))
        assertEquals("a, b, c +1", Fmt.list(listOf("a", "b", "c", "d")))
    }
}
