package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class RouterTuneTest {
    private val one = "<response><WifiChannel>6</WifiChannel><WifiMode>b/g/n</WifiMode><WifiTxPwrPcnt>50</WifiTxPwrPcnt></response>"

    @Test fun hanyaPilihanSahYangDikirim() {
        val c = Tune.changes(one, mapOf("WifiChannel" to "11", "WifiMode" to "a/n", "WifiTxPwrPcnt" to "50"))
        assertEquals(listOf(WifiChange("WifiChannel", "6", "11")), c)
    }

    @Test fun duaPitaTidakDiubah() {
        val two = "<response><WifiChannel>0</WifiChannel><WifiChannel>0</WifiChannel></response>"
        assertTrue(Tune.fields(two).single().options.isEmpty())
    }

    @Test fun daftarPerangkat() {
        val d = Tune.devices("<response><Hosts><Host><HostName>A &amp; B</HostName><IpAddress>192.168.8.5;fe80::1</IpAddress></Host></Hosts></response>")!!
        assertEquals("A & B", d.single().name)
        assertEquals("192.168.8.5", d.single().ip)
    }
}
