package com.frostbyte.identityshield.audit

import androidx.webkit.WebViewFeature

/** Reports configured protection only; this is not a network leak test. */
object WebRtcAudit {
    fun configurationStatus(blockWebRtc: Boolean, javaScriptEnabled: Boolean): String {
        if (!blockWebRtc) return "WebRTC: pemblokiran nonaktif; halaman dapat memakai WebRTC."
        val docStart = WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)
        return when {
            docStart -> "WebRTC: pemblokiran skrip document-start tersedia. Ini status konfigurasi, bukan bukti bebas kebocoran."
            javaScriptEnabled -> "WebRTC: document-start tidak tersedia; aplikasi mematikan JavaScript halaman sebagai fallback."
            else -> "WebRTC: JavaScript halaman nonaktif. Ini status konfigurasi, bukan bukti bebas kebocoran."
        }
    }
}
