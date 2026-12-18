package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class NetMapAssetsTest {
    @Test fun rootDanKosongJadiBerandaBundle() {
        assertEquals("index.html", NetMapAssets.resolve("/"))
        assertEquals("index.html", NetMapAssets.resolve(null))
        assertEquals("index.html", NetMapAssets.resolve(""))
    }

    @Test fun assetDanSampelDipetakanKeDalamBundle() {
        assertEquals("assets/index-BsJ9xFyu.js", NetMapAssets.resolve("/assets/index-BsJ9xFyu.js"))
        assertEquals("samples/cellular-network-example.csv", NetMapAssets.resolve("/samples/cellular-network-example.csv"))
    }

    @Test fun pathYangKeluarDariBundleDitolak() {
        assertNull(NetMapAssets.resolve("/../rahasia.txt"))
        assertNull(NetMapAssets.resolve("/assets/..%2Frahasia"))
        assertNull(NetMapAssets.resolve("/a\\b"))
    }

    @Test fun modulJavaScriptWajibBerMimeJavaScript() {
        assertEquals("text/javascript", NetMapAssets.mimeFor("assets/index.js"))
        assertEquals("text/html", NetMapAssets.mimeFor("index.html"))
        assertEquals("text/css", NetMapAssets.mimeFor("assets/a.css"))
        assertEquals("text/csv", NetMapAssets.mimeFor("samples/contoh.csv"))
        assertEquals("font/woff2", NetMapAssets.mimeFor("f.woff2"))
        assertEquals("application/octet-stream", NetMapAssets.mimeFor("tanpa-ekstensi"))
    }

    @Test fun encodingHanyaUntukTeks() {
        assertEquals("utf-8", NetMapAssets.encodingFor("text/javascript"))
        assertEquals("utf-8", NetMapAssets.encodingFor("application/json"))
        assertNull(NetMapAssets.encodingFor("image/webp"))
    }

    @Test fun hanyaDomainBundleYangDiizinkan() {
        assertTrue(NetMapAssets.isBundleHost("appassets.androidplatform.net"))
        assertFalse(NetMapAssets.isBundleHost("fonts.googleapis.com"))
        assertFalse(NetMapAssets.isBundleHost(null))
    }

    @Test fun namaBerkasEksporAman() {
        assertEquals("a_b_c.csv", NetMapAssets.sanitizeFileName("a/b c.csv"))
        assertEquals("rf-atlas-2026-12-18.json", NetMapAssets.sanitizeFileName("rf-atlas-2026-12-18.json"))
        assertEquals("rf-atlas.txt", NetMapAssets.sanitizeFileName(null))
        assertEquals("rf-atlas.txt", NetMapAssets.sanitizeFileName("..."))
    }

    @Test fun skripJembatanTidakMemakaiDolar() {
        // String mentah Kotlin; tanda dolar akan dianggap templat dan merusak skrip.
        assertFalse(NetMapAssets.SHIM_JS.contains('$'))
        assertTrue(NetMapAssets.SHIM_JS.contains("WrtBridge.saveFile"))
        assertTrue(NetMapAssets.SHIM_JS.contains("WrtBridge.requestImport"))
    }

    @Test fun skripJembatanPunyaHapusTitikNyata() {
        assertTrue(NetMapAssets.SHIM_JS.contains("__wrtLiveClear"))
        assertTrue(NetMapAssets.SHIM_JS.contains("__wrtLivePush"))
        assertTrue(NetMapAssets.SHIM_JS.contains("__wrtLiveRows"))
        assertTrue(NetMapAssets.SHIM_JS.contains("__wrtAddNodes"))
    }
}
