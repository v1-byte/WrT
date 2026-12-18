package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Kecepatan WiFi router Huawei: XML, sandi login, rencana perubahan, cadangan. Tanpa router sungguhan. */
class RouterWifiTest {
    private val wlan = """<?xml version="1.0" encoding="UTF-8"?>
<response><WifiSsid>Rumah</WifiSsid><WifiChannel>6</WifiChannel><WifiMode>b/g</WifiMode>
<WifiTxPwrPcnt>60</WifiTxPwrPcnt><WifiMaxAssoc>10</WifiMaxAssoc><WifiRestart>0</WifiRestart></response>"""

    // ---- XML ----
    @Test fun getAndHasAreExactAndCaseInsensitive() {
        assertEquals("Rumah", HiLinkXml.get(wlan, "WifiSsid"))
        assertEquals("6", HiLinkXml.get(wlan, "wifichannel"))
        assertNull(HiLinkXml.get(wlan, "WifiMod"))          // bukan awalan dari WifiMode
        assertTrue(HiLinkXml.has(wlan, "WifiMode"))
        assertFalse(HiLinkXml.has(wlan, "WifiBandwidth"))
    }

    @Test fun setChangesOnlyThatField() {
        val s = HiLinkXml.set(wlan, "WifiTxPwrPcnt", "100")
        assertEquals("100", HiLinkXml.get(s, "WifiTxPwrPcnt"))
        assertEquals("Rumah", HiLinkXml.get(s, "WifiSsid"))
        assertEquals("10", HiLinkXml.get(s, "WifiMaxAssoc"))
    }

    @Test fun setReplacesEveryBlockOfDualBandRouters() {
        val multi = "<response><Ssids><Ssid><WifiChannel>1</WifiChannel></Ssid><Ssid><WifiChannel>36</WifiChannel></Ssid></Ssids></response>"
        val s = HiLinkXml.set(multi, "WifiChannel", "0")
        assertEquals(2, Regex("<WifiChannel>0</WifiChannel>").findAll(s).count())
    }

    @Test fun setEscapesValues() {
        assertEquals("a&lt;b", HiLinkXml.get(HiLinkXml.set("<r><X>1</X></r>", "X", "a<b"), "X"))
    }

    @Test fun errorsAndOk() {
        assertEquals(108006, HiLinkXml.errorCode("<?xml version=\"1.0\"?><error><code>108006</code><message></message></error>"))
        assertNull(HiLinkXml.errorCode(wlan))
        assertTrue(HiLinkXml.isOk("<?xml version=\"1.0\"?><response>OK</response>"))
        assertFalse(HiLinkXml.isOk("<error><code>1</code></error>"))
    }

    @Test fun toRequestRenamesRootAndDropsOldDeclaration() {
        val r = HiLinkXml.toRequest(wlan)
        assertTrue(r.startsWith("<?xml version=\"1.0\" encoding=\"UTF-8\"?><request>"))
        assertTrue(r.endsWith("</request>"))
        assertFalse(r.contains("response"))
        assertEquals(1, Regex("<\\?xml").findAll(r).count())
    }

    // ---- Sandi login ----
    @Test fun base64MatchesReference() {
        val cases = mapOf("" to "", "f" to "Zg==", "fo" to "Zm8=", "foo" to "Zm9v", "foob" to "Zm9vYg==",
            "fooba" to "Zm9vYmE=", "foobar" to "Zm9vYmFy")
        for ((k, v) in cases) assertEquals(k, v, HiLinkAuth.b64(k))
    }

    @Test fun passwordType4MatchesReferenceVector() {
        // Dihitung terpisah dengan pustaka standar Python (sha256 + base64), rumus huawei-lte-api.
        assertEquals(
            "NTY2MmQ1NWYzYzYyZGU0Zjc3NDBiNTUzNWZhZmViZGE0NGY2Y2ZhM2ZkZDNmYmZlMDE5OWZlYTczYzU3NDA1Zg==",
            HiLinkAuth.passwordType4("admin", "rahasia", "TOKEN123"),
        )
        assertEquals("cmFoYXNpYQ==", HiLinkAuth.passwordType0("rahasia"))
    }

    @Test fun loginBodyEscapesUserName() {
        val b = HiLinkAuth.loginBody("a&b", "HASH", 4)
        assertTrue(b.contains("<Username>a&amp;b</Username>"))
        assertTrue(b.contains("<password_type>4</password_type>"))
    }

    // ---- Rencana percepatan ----
    @Test fun planRaisesOnlySlowSettings() {
        val c = WifiBoost.plan(wlan).associateBy { it.tag }
        assertEquals("100", c.getValue(WifiBoost.TX_POWER).to)
        assertEquals("b/g/n", c.getValue(WifiBoost.MODE).to)
        assertEquals("0", c.getValue(WifiBoost.CHANNEL).to)
        assertEquals(3, c.size)
    }

    @Test fun planLeavesFastSettingsAlone() {
        val fast = "<response><WifiChannel>0</WifiChannel><WifiMode>b/g/n</WifiMode><WifiTxPwrPcnt>100</WifiTxPwrPcnt></response>"
        assertTrue(WifiBoost.plan(fast).isEmpty())
        // Mode lain (mis. 5 GHz "a/n/ac" atau "n" saja) tidak disentuh; kolom yang tidak ada tidak dibuat.
        assertTrue(WifiBoost.plan("<response><WifiMode>a/n/ac</WifiMode></response>").isEmpty())
        assertTrue(WifiBoost.plan("<response><WifiSsid>x</WifiSsid></response>").isEmpty())
    }

    @Test fun bodyAppliesChangesAndSetsRestart() {
        val body = WifiBoost.body(wlan, WifiBoost.plan(wlan))
        assertEquals("100", HiLinkXml.get(body, WifiBoost.TX_POWER))
        assertEquals("b/g/n", HiLinkXml.get(body, WifiBoost.MODE))
        assertEquals("0", HiLinkXml.get(body, WifiBoost.CHANNEL))
        assertEquals("1", HiLinkXml.get(body, WifiBoost.RESTART))
        assertEquals("Rumah", HiLinkXml.get(body, "WifiSsid"))
        assertTrue(body.contains("<request>"))
    }

    @Test fun bodyAddsRestartWhenMissing() {
        val x = "<response><WifiTxPwrPcnt>50</WifiTxPwrPcnt></response>"
        val body = WifiBoost.body(x, WifiBoost.plan(x))
        assertEquals("1", HiLinkXml.get(body, WifiBoost.RESTART))
    }

    @Test fun summaryAndDescribeAreReadable() {
        assertEquals("b/g · Kanal 6 · Daya 60%", WifiBoost.summary(wlan))
        assertEquals("—", WifiBoost.summary("<response></response>"))
        assertTrue(WifiBoost.describe(WifiBoost.plan(wlan)).contains("daya 60% → 100%"))
    }

    // ---- Alamat, mode jaringan, cadangan ----
    @Test fun onlyKnownRouterAddressesAreAllowed() {
        assertTrue(RouterHost.valid("192.168.8.1"))
        assertFalse(RouterHost.valid("8.8.8.8"))
        assertFalse(RouterHost.valid("evil.example"))
        assertFalse(RouterHost.valid(null))
        assertEquals(RouterHost.DEFAULT, RouterHost.normalize("10.0.0.5"))
    }

    @Test fun netModeLabels() {
        assertEquals("4G saja", NetMode.label("03"))
        assertEquals("Otomatis", NetMode.label("00"))
        assertEquals("—", NetMode.label(null))
    }

    @Test fun backupKeepsFirstOriginalValues() {
        val first = RouterBackup.merge("", mapOf("WifiTxPwrPcnt" to "60"), "00")
        val second = RouterBackup.merge(first, mapOf("WifiTxPwrPcnt" to "100", "WifiMode" to "b/g"), "03")
        assertEquals("60", RouterBackup.wifi(second)["WifiTxPwrPcnt"])   // tidak tertimpa nilai yang sudah dinaikkan
        assertEquals("b/g", RouterBackup.wifi(second)["WifiMode"])
        assertEquals("00", RouterBackup.net(second))
        assertTrue(RouterBackup.wifi("rusak").isEmpty())
        assertNull(RouterBackup.net(""))
    }

    @Test fun errorMessagesAreUsefulAndLoginRetryCodesKnown() {
        assertTrue(HiLinkError.describe(108006).contains("salah"))
        assertTrue(HiLinkError.describe(99999).contains("99999"))
        assertTrue(HiLinkError.needsLogin(125002))
        assertFalse(HiLinkError.needsLogin(108006))      // sandi salah: jangan diulang otomatis
    }

    // ---- Halaman router di dalam W-Enggine ----
    @Test fun skinCssUsesPaletteColorsWithoutAlpha() {
        val css = RouterSkin.css(0xF2101318.toInt(), 0xFF1B2028.toInt(), 0xFFF2F4F8.toInt(), 0xFFA3ABB8.toInt(),
            0xFFFF8A1F.toInt(), 0xFF2E3541.toInt(), 0xFF34D399.toInt(), 0xFFF87171.toInt())
        assertTrue(css.contains("--wb:#101318"))          // alfa F2 dibuang: latar halaman harus buram
        assertTrue(css.contains("--wa:#FF8A1F"))
        assertTrue(css.contains("background:var(--wb)!important"))
        assertFalse(css.contains("background-image:none!important;color:var(--wt)"))   // gambar latar umum tidak dihapus
    }

    @Test fun skinScriptEscapesAndIsIdempotent() {
        val js = RouterSkin.script("a{content:'x'}\nb{}")
        assertTrue(js.contains("getElementById('wrt-skin')"))
        assertTrue(js.contains("content:\\'x\\'"))
        assertFalse(js.contains("\n"))                    // tidak ada baris baru mentah di dalam string JS
        assertEquals(1, Regex("createElement").findAll(js).count())
    }

    @Test fun onlyRouterHostIsLoadedInThePane() {
        assertTrue(RouterSkin.sameHost("http://192.168.8.1/html/content.html#home", "192.168.8.1"))
        assertTrue(RouterSkin.sameHost("http://192.168.8.1/api/x", "192.168.8.1"))
        assertFalse(RouterSkin.sameHost("http://evil.example/", "192.168.8.1"))
        assertFalse(RouterSkin.sameHost("http://192.168.8.1.evil.example/", "192.168.8.1"))
        assertFalse(RouterSkin.sameHost("javascript:alert(1)", "192.168.8.1"))
        assertFalse(RouterSkin.sameHost(null, "192.168.8.1"))
        assertEquals("http://192.168.8.1/html/content.html", RouterSkin.homeUrl("192.168.8.1"))
    }
}
