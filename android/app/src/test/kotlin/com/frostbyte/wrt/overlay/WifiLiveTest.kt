package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Bagian WiFi di kolom W-Enggine: Lapis 1 (HP) dan Lapis 2 (router tanpa sandi). Tanpa HP dan tanpa router. */
class WifiLiveTest {
    private fun n(ch: Int) = Neighbor(ch, 2407 + ch * 5, "aa:bb:cc:00:00:%02x".format(ch))

    private fun detail(
        ch: Int? = 6, mhz: Int? = 2437, rssi: Int? = -60, sec: String? = "WPA2",
    ) = WifiDetail(onWifi = true, ssid = "Rumah", channel = ch, freqMhz = mhz, rssi = rssi, security = sec)

    // ---- Lapis 1: format ----
    @Test fun channelFromFrequency() {
        assertEquals(1, WifiFmt.channel(2412))
        assertEquals(6, WifiFmt.channel(2437))
        assertEquals(13, WifiFmt.channel(2472))
        assertEquals(14, WifiFmt.channel(2484))
        assertEquals(36, WifiFmt.channel(5180))
        assertEquals(149, WifiFmt.channel(5745))
        assertEquals(1, WifiFmt.channel(5955))
        assertEquals(2, WifiFmt.channel(5935))
        assertNull(WifiFmt.channel(0))
        assertNull(WifiFmt.channel(900))
    }

    @Test fun widthAndStandard() {
        assertEquals("20 MHz", WifiFmt.width(0))
        assertEquals("80 MHz", WifiFmt.width(2))
        assertEquals("160 MHz", WifiFmt.width(3))
        assertNull(WifiFmt.width(null))
        assertNull(WifiFmt.width(99))
        assertEquals("Wi‑Fi 5 (ac)", WifiFmt.standard(5))
        assertEquals("Wi‑Fi 6 (ax)", WifiFmt.standard(6))
        assertNull(WifiFmt.standard(0))          // 0 = tidak diketahui
        assertNull(WifiFmt.standard(null))
    }

    @Test fun securityFromCapabilities() {
        assertEquals("WPA2", WifiFmt.security("[WPA2-PSK-CCMP][RSN-PSK-CCMP][ESS][WPS]"))
        assertEquals("WPA3", WifiFmt.security("[RSN-SAE-CCMP][ESS]"))
        assertEquals("WPA2/WPA3", WifiFmt.security("[RSN-PSK+SAE-CCMP][ESS]"))
        assertEquals("WPA/WPA2", WifiFmt.security("[WPA-PSK-TKIP][WPA2-PSK-CCMP][ESS]"))
        assertEquals("WPA", WifiFmt.security("[WPA-PSK-TKIP][ESS]"))
        assertEquals("WEP", WifiFmt.security("[WEP][ESS]"))
        assertEquals("WPA2‑Enterprise", WifiFmt.security("[WPA2-EAP/SHA1-CCMP][ESS]"))
        assertEquals("Terbuka", WifiFmt.security("[ESS]"))
        assertNull(WifiFmt.security(null))       // tidak ketemu di hasil pindai: jangan menebak
    }

    @Test fun signalWordsFollowTheBarThresholds() {
        assertEquals("Sangat kuat", WifiFmt.signalWord(-50))
        assertEquals("Baik", WifiFmt.signalWord(-60))
        assertEquals("Sedang", WifiFmt.signalWord(-70))
        assertEquals("Lemah", WifiFmt.signalWord(-80))
        assertEquals(Tone.NORMAL, WifiFmt.tone(null))
        assertEquals(Tone.BAD, WifiFmt.tone(-90))
        assertEquals(Tone.WARN, WifiFmt.tone(-70))
        assertEquals(Tone.GOOD, WifiFmt.tone(-50))
    }

    @Test fun sizeText() {
        assertEquals("512 B", WifiFmt.size(512))
        assertEquals("2 KB", WifiFmt.size(2048))
        assertEquals("1.5 MB", WifiFmt.size(1_572_864))
        assertEquals("2.00 GB", WifiFmt.size(2L * 1024 * 1024 * 1024))
    }

    // ---- Lapis 1: baris ----
    @Test fun rowsWhenNotOnWifi() {
        val d = WifiDetail.NONE
        assertEquals("Tidak tersambung Wi‑Fi", WifiRows.name(d))
        assertEquals("—", WifiRows.band(d))
        assertEquals("—", WifiRows.channel(d))
        assertEquals("—", WifiRows.link(d))
        assertEquals("—", WifiRows.signal(d))
    }

    @Test fun rowsWhenConnected() {
        val d = WifiDetail(
            onWifi = true, ssid = "Rumah", security = "WPA2", band = "5 GHz", standard = "Wi‑Fi 5 (ac)",
            channel = 36, width = "80 MHz", linkMbps = 866, rxMbps = 780, txMbps = 650, rssi = -58,
        )
        assertEquals("Rumah · WPA2", WifiRows.name(d))
        assertEquals("5 GHz · Wi‑Fi 5 (ac)", WifiRows.band(d))
        assertEquals("36 · 80 MHz", WifiRows.channel(d))
        assertEquals("866 Mbps (↓780 ↑650)", WifiRows.link(d))
        assertEquals("Baik · -58 dBm", WifiRows.signal(d))
    }

    @Test fun missingPiecesAreSkippedNotInvented() {
        val d = WifiDetail(onWifi = true, ssid = "Rumah", band = "2,4 GHz", channel = 6)
        assertEquals("Rumah", WifiRows.name(d))
        assertEquals("2,4 GHz", WifiRows.band(d))
        assertEquals("6", WifiRows.channel(d))
        assertEquals("—", WifiRows.link(d))
        assertEquals("—", WifiRows.signal(d))
    }

    @Test fun hiddenNameShowsTheReason() {
        val d = WifiDetail(onWifi = true, ssid = null, hiddenReason = "Nama disembunyikan (nyalakan Lokasi HP)")
        assertEquals("Nama disembunyikan (nyalakan Lokasi HP)", WifiRows.name(d))
    }

    @Test fun addressRows() {
        val d = WifiDetail(
            onWifi = true, ssid = "Rumah", ip = "192.168.1.23", prefix = 24, gateway = "192.168.1.1",
            dns = listOf("192.168.1.1", "8.8.8.8"),
        )
        assertEquals("192.168.1.23/24", WifiRows.ip(d))
        assertEquals("192.168.1.1", WifiRows.gateway(d))
        assertEquals("192.168.1.1, 8.8.8.8", WifiRows.dns(d))
    }

    @Test fun addressRowsSkipWhatIsMissing() {
        val d = WifiDetail(onWifi = true, ssid = "Rumah", ip = "10.0.0.5")
        assertEquals("10.0.0.5", WifiRows.ip(d))                       // tanpa panjang awalan: IP saja
        assertEquals("10.0.0.5", WifiRows.ip(d.copy(prefix = 0)))      // awalan mustahil: diabaikan
        assertEquals("—", WifiRows.gateway(d))
        assertEquals("—", WifiRows.dns(d))
        val off = WifiDetail.NONE
        assertEquals("—", WifiRows.ip(off))
        assertEquals("—", WifiRows.gateway(off))
        assertEquals("—", WifiRows.dns(off))
    }

    @Test fun dnsListIsShortened() {
        val d = WifiDetail(onWifi = true, dns = listOf("1.1.1.1", "1.0.0.1", "8.8.8.8", "8.8.4.4", "9.9.9.9"))
        assertEquals("1.1.1.1, 1.0.0.1, 8.8.8.8 +2", WifiRows.dns(d))
    }

    @Test fun securityFromAndroidTypeIsOnlyAFallback() {
        assertEquals("Terbuka", WifiFmt.securityType(0))
        assertEquals("WEP", WifiFmt.securityType(1))
        assertEquals("WPA/WPA2", WifiFmt.securityType(2))
        assertEquals("WPA2‑Enterprise", WifiFmt.securityType(3))
        assertEquals("WPA3", WifiFmt.securityType(4))
        assertEquals("WPA3‑Enterprise", WifiFmt.securityType(5))
        assertEquals("WPA3‑Enterprise", WifiFmt.securityType(9))
        assertEquals("OWE (terenkripsi)", WifiFmt.securityType(6))
        assertNull(WifiFmt.securityType(-1))      // tidak diketahui: jangan ditebak
        assertNull(WifiFmt.securityType(null))
        assertNull(WifiFmt.securityType(99))
    }

    @Test fun fixButtonMatchesTheMissingPiece() {
        fun hidden(c: WifiHidden?) = WifiDetail(onWifi = true, ssid = null, hiddenCause = c)
        assertEquals(WifiFix.ALLOW_LOCATION, WifiFix.of(hidden(WifiHidden.PERMISSION)))
        assertEquals(WifiFix.TURN_ON_LOCATION, WifiFix.of(hidden(WifiHidden.LOCATION_OFF)))
        assertNull(WifiFix.of(hidden(WifiHidden.OTHER)))                       // sebab lain: tidak ada tombol
        assertNull(WifiFix.of(hidden(null)))
        assertNull(WifiFix.of(WifiDetail(onWifi = true, ssid = "Rumah", hiddenCause = WifiHidden.PERMISSION)))
        assertNull(WifiFix.of(WifiDetail(onWifi = false, hiddenCause = WifiHidden.PERMISSION)))
        assertNull(WifiFix.of(null))
    }

    @Test fun hiddenReasonTextsStayTheSame() {
        assertEquals("Nama disembunyikan (izinkan Lokasi untuk WRT)", WifiFix.reason(WifiHidden.PERMISSION))
        assertEquals("Nama disembunyikan (nyalakan Lokasi HP)", WifiFix.reason(WifiHidden.LOCATION_OFF))
        assertEquals("Nama disembunyikan oleh Android", WifiFix.reason(WifiHidden.OTHER))
    }

    // ---- Saran satu baris ----
    @Test fun crowdedChannelSuggestsTheQuietestOne() {
        // Contoh dari rancangan: "Kanal 6 ramai, pindah ke 11".
        val others = listOf(6, 6, 5, 7, 2, 1).map(::n)
        assertEquals("Kanal 6 ramai (5 WiFi lain), pindah ke 11", WifiAdvice.pick(detail(), others))
    }

    @Test fun quietChannelGivesNoAdvice() {
        assertNull(WifiAdvice.pick(detail(), listOf(6, 11).map(::n)))
        assertNull(WifiAdvice.pick(detail(), emptyList()))
    }

    @Test fun noAdviceWhenEveryOtherChannelIsJustAsBusy() {
        val busy = listOf(1, 1, 1, 6, 6, 6, 11, 11, 11).map(::n)
        assertNull(WifiAdvice.pick(detail(), busy))
    }

    @Test fun fiveGhzOnlyCountsTheSameChannel() {
        val d = detail(ch = 36, mhz = 5180)
        val others = listOf(36, 36, 36, 40).map { Neighbor(it, 5000 + it * 5, "x$it") }
        assertEquals("Kanal 36 ramai (3 WiFi lain), pindah ke 44", WifiAdvice.pick(d, others))   // 40 ada 1 tetangga, 44 kosong
    }

    @Test fun otherBandNeighborsAreIgnored() {
        val d = detail(ch = 6, mhz = 2437)
        val fiveGhz = listOf(36, 36, 36, 36).map { Neighbor(it, 5000 + it * 5, "x$it") }
        assertNull(WifiAdvice.pick(d, fiveGhz))
    }

    @Test fun securityAndWeakSignalComeFirst() {
        val crowd = listOf(6, 6, 5, 7, 2, 1).map(::n)
        assertTrue(WifiAdvice.pick(detail(sec = "Terbuka"), crowd)!!.contains("tanpa sandi"))
        assertTrue(WifiAdvice.pick(detail(sec = "WEP"), crowd)!!.contains("WEP"))
        assertTrue(WifiAdvice.pick(detail(rssi = -85), crowd)!!.startsWith("Sinyal lemah (-85 dBm)"))
        assertNotNull(WifiAdvice.pick(detail(rssi = -60), crowd))      // tanpa sebab lain: saran kanal
    }

    @Test fun noAdviceWhenOffline() {
        assertNull(WifiAdvice.pick(WifiDetail.NONE, listOf(6, 6, 6, 6).map(::n)))
        assertNull(WifiAdvice.pick(null, emptyList()))
    }

    @Test fun sixGhzNeverGetsAChannelTip() {
        assertNull(WifiAdvice.channelTip(5, 5975, listOf(5, 5, 5, 5).map { Neighbor(it, 5975, "x") }))
    }

    // ---- Lapis 2: jawaban HiLink ----
    private val status = """<?xml version="1.0" encoding="UTF-8"?>
<response><ConnectionStatus>901</ConnectionStatus><SignalIcon>3</SignalIcon><maxsignal>5</maxsignal>
<CurrentNetworkType>19</CurrentNetworkType><CurrentNetworkTypeEx>101</CurrentNetworkTypeEx>
<CurrentWifiUser>4</CurrentWifiUser><TotalWifiUser>32</TotalWifiUser></response>"""

    @Test fun numbersLoseTheirUnits() {
        assertEquals(-95, HiLinkLive.num("-95dBm"))
        assertEquals(10, HiLinkLive.num("10dB"))
        assertNull(HiLinkLive.num(""))
        assertNull(HiLinkLive.num(null))
        assertEquals(-95, HiLinkLive.int("<response><rsrp>-95dBm</rsrp></response>", "rsrp"))
        assertNull(HiLinkLive.int("<response><rsrp></rsrp></response>", "rsrp"))
    }

    @Test fun statusFields() {
        assertEquals(4, HiLinkLive.int(status, "CurrentWifiUser"))
        assertEquals(3, HiLinkLive.int(status, "SignalIcon"))
        assertEquals(5, HiLinkLive.int(status, "maxsignal"))
    }

    @Test fun trafficFieldsAreNotMixedUp() {
        val t = "<response><CurrentDownload>1000</CurrentDownload><CurrentDownloadRate>250</CurrentDownloadRate></response>"
        assertEquals(1000L, HiLinkLive.long(t, "CurrentDownload"))
        assertEquals(250L, HiLinkLive.long(t, "CurrentDownloadRate"))
        assertNull(HiLinkLive.long(t, "CurrentUpload"))
    }

    @Test fun networkTypes() {
        assertEquals("4G", HiLinkLive.networkType("101", "19"))
        assertEquals("4G", HiLinkLive.networkType("", "19"))
        assertEquals("4G+", HiLinkLive.networkType("1011", null))
        assertEquals("3G", HiLinkLive.networkType("45", null))
        assertEquals("2G", HiLinkLive.networkType(null, "3"))
        assertEquals("3G", HiLinkLive.networkType("17", null))      // HSPA+ 64QAM
        assertEquals("3G", HiLinkLive.networkType(null, "18"))      // HSPA+ MIMO
        assertEquals("Tanpa layanan", HiLinkLive.networkType("0", null))
        assertEquals("Kode 999", HiLinkLive.networkType("999", null))     // tidak menebak
        assertNull(HiLinkLive.networkType(null, null))
    }

    @Test fun operatorNameThenCodeFallback() {
        assertEquals("Telkomsel", HiLinkLive.operator("<response><FullName>Telkomsel</FullName><Numeric>51010</Numeric></response>"))
        assertEquals("T", HiLinkLive.operator("<response><FullName></FullName><ShortName>T</ShortName></response>"))
        assertEquals("XL", HiLinkLive.operator("<response><FullName></FullName><Numeric>51011</Numeric></response>"))
        assertEquals("XL", HiLinkLive.operator("<response><Numeric>51008</Numeric></response>"))      // AXIS
        assertNull(HiLinkLive.operator("<response><Numeric>99999</Numeric></response>"))
        assertNull(HiLinkLive.operator(null))
    }

    // ---- Lapis 2: baris ----
    @Test fun deviceRowExactVersusEstimate() {
        assertEquals("4 terhubung", RouterRows.devices(RouterLive(devices = 4)))
        assertEquals("±5 perangkat aktif", RouterRows.devices(RouterLive(devices = 5, devicesApprox = true)))
        assertEquals("—", RouterRows.devices(RouterLive()))
        assertEquals("—", RouterRows.devices(null))
    }

    @Test fun lteRow() {
        val l = RouterLive(operator = "Telkomsel", netType = "4G", bars = 3, maxBars = 5, rsrp = -95, sinr = 10)
        assertEquals("Telkomsel · 4G · 3/5 · -95 dBm · SINR 10 dB", RouterRows.lte(l))
        assertEquals("—", RouterRows.lte(RouterLive()))
        assertEquals("Router minta login", RouterRows.lte(RouterLive(locked = true)))
    }

    @Test fun lteRowExplainsWhyThereIsNoData() {
        assertEquals("Router ini tidak membuka data tanpa sandi", RouterRows.lte(RouterLive(note = RouterNote.NOT_HILINK)))
        assertEquals("Router tidak menjawab", RouterRows.lte(RouterLive(note = RouterNote.UNREACHABLE)))
        assertEquals("Alamat router tidak didukung", RouterRows.lte(RouterLive(note = RouterNote.UNKNOWN_ADDRESS)))
        // Minta login lebih spesifik daripada sebab umum; data yang ada selalu menang atas penjelasan.
        assertEquals("Router minta login", RouterRows.lte(RouterLive(locked = true, note = RouterNote.NOT_HILINK)))
        assertEquals("4G", RouterRows.lte(RouterLive(netType = "4G", note = RouterNote.NOT_HILINK)))
        assertEquals("—", RouterRows.data(RouterLive(note = RouterNote.NOT_HILINK)))      // penjelasan cukup sekali, di baris 4G
    }

    @Test fun lteToneFollowsRsrp() {
        assertEquals(Tone.GOOD, RouterRows.lteTone(RouterLive(rsrp = -80)))
        assertEquals(Tone.GOOD, RouterRows.lteTone(RouterLive(rsrp = -95)))
        assertEquals(Tone.WARN, RouterRows.lteTone(RouterLive(rsrp = -100)))
        assertEquals(Tone.BAD, RouterRows.lteTone(RouterLive(rsrp = -110)))
        assertEquals(Tone.NORMAL, RouterRows.lteTone(RouterLive()))
        assertEquals(Tone.NORMAL, RouterRows.lteTone(null))
    }

    @Test fun weakLteSignalGivesOneLineOfAdvice() {
        val crowd = listOf(6, 6, 5, 7, 2, 1).map(::n)
        val weak = RouterLive(rsrp = -110)
        assertEquals("Sinyal 4G router lemah (-110 dBm). Pindahkan router dekat jendela atau tempat lebih tinggi.", WifiAdvice.lteTip(weak))
        assertEquals(WifiAdvice.LTE_WEAK_DBM, -105)
        assertNull(WifiAdvice.lteTip(RouterLive(rsrp = -105 + 1)))
        assertNotNull(WifiAdvice.lteTip(RouterLive(rsrp = -105)))                 // batas ikut lemah
        assertNull(WifiAdvice.lteTip(RouterLive()))
        assertNull(WifiAdvice.lteTip(null))
        // Urutan: keamanan, sinyal WiFi, sinyal 4G, baru kanal ramai.
        assertTrue(WifiAdvice.pick(detail(sec = "WEP"), crowd, weak)!!.contains("WEP"))
        assertTrue(WifiAdvice.pick(detail(rssi = -85), crowd, weak)!!.startsWith("Sinyal lemah"))
        assertTrue(WifiAdvice.pick(detail(), crowd, weak)!!.startsWith("Sinyal 4G router lemah"))
        assertTrue(WifiAdvice.pick(detail(), crowd, RouterLive(rsrp = -90))!!.startsWith("Kanal 6 ramai"))
        assertNull(WifiAdvice.pick(WifiDetail.NONE, crowd, weak))                 // tidak di WiFi: tidak ada saran
    }

    @Test fun dataRowPrefersMonthOverSession() {
        val l = RouterLive(
            downBps = 1_572_864L, upBps = 2048L, sessionDown = 5L, sessionUp = 5L,
            monthDown = 3L * 1024 * 1024 * 1024, monthUp = 100L * 1024 * 1024,
        )
        assertEquals("↓ 1.5 MB/s · ↑ 2 KB/s\nBulan ini ↓ 3.00 GB · ↑ 100.0 MB", RouterRows.data(l))
        val s = RouterLive(sessionDown = 2048L, sessionUp = 1024L)
        assertEquals("Sesi ↓ 2 KB · ↑ 1 KB", RouterRows.data(s))
        assertEquals("—", RouterRows.data(RouterLive()))
        assertEquals("Router minta login", RouterRows.data(RouterLive(locked = true)))
    }

    // ---- Lapis 2: perkiraan jumlah perangkat ----
    @Test fun hostsCoverTheSubnetWithoutSelf() {
        val h = LanScan.hosts("192.168.8.100", 24)!!
        assertEquals(253, h.size)
        assertFalse("192.168.8.100" in h)
        assertTrue("192.168.8.1" in h)
        assertTrue("192.168.8.254" in h)
        assertFalse("192.168.8.0" in h)
        assertFalse("192.168.8.255" in h)
    }

    @Test fun bigSubnetsAreNarrowedToSlash24() {
        assertEquals(253, LanScan.hosts("10.1.2.3", 8)!!.size)
        assertEquals(253, LanScan.hosts("172.16.5.9", 16)!!.size)
        assertTrue(LanScan.hosts("10.1.2.3", 8)!!.all { it.startsWith("10.1.2.") })
    }

    @Test fun smallSubnetsStayInsideTheirRange() {
        val h = LanScan.hosts("192.168.8.130", 26)!!          // 192.168.8.128/26 -> .129 sampai .190
        assertEquals(61, h.size)
        assertTrue(h.all { it.substringAfterLast('.').toInt() in 129..190 })
        assertEquals(1, LanScan.hosts("192.168.8.2", 30)!!.size)
    }

    @Test fun neverScansPublicOrBrokenAddresses() {
        assertNull(LanScan.hosts("8.8.8.8", 24))
        assertNull(LanScan.hosts("172.32.0.1", 24))
        assertNull(LanScan.hosts("100.64.0.9", 24))
        assertNull(LanScan.hosts(null, 24))
        assertNull(LanScan.hosts("bukan-ip", 24))
        assertNull(LanScan.hosts("192.168.8.300", 24))
        assertTrue(LanScan.isPrivate("172.31.255.1"))
        assertFalse(LanScan.isPrivate("172.15.0.1"))
    }

    @Test fun estimateCountsOthersPlusThisPhone() {
        assertEquals(3, LanScan.estimate(listOf("192.168.8.1", "192.168.8.5", "192.168.8.7"), "192.168.8.1"))
        assertEquals(1, LanScan.estimate(emptyList(), "192.168.8.1"))      // hanya HP ini
        assertEquals(2, LanScan.estimate(listOf("192.168.8.9"), null))
    }

    @Test fun sweepKeepsOrderAndOnlyLiveHosts() {
        val hosts = listOf("10.0.0.1", "10.0.0.2", "10.0.0.3", "10.0.0.4")
        assertEquals(listOf("10.0.0.1", "10.0.0.3"), LanScan.sweep(hosts, threads = 3) { it == "10.0.0.1" || it == "10.0.0.3" })
        assertEquals(emptyList<String>(), LanScan.sweep(emptyList()) { true })
    }

    @Test fun aFailingProbeDoesNotBreakTheSweep() {
        val got = LanScan.sweep(listOf("a", "b", "c")) { if (it == "b") throw IllegalStateException() else true }
        assertEquals(listOf("a", "c"), got)
    }

    // ---- Bagian lipat ----
    @Test fun wifiSectionSitsAfterNetworkAndKeepsFixedOrder() {
        assertEquals(listOf("net", "wifi", "server", "speed", "sys"), Sections.ALL)
        var csv = Sections.toggle("", Sections.WIFI)
        assertEquals("wifi", csv)
        csv = Sections.toggle(csv, Sections.NET)
        assertEquals("net,wifi", csv)
        assertTrue(Sections.isCollapsed(csv, Sections.WIFI))
    }
}
