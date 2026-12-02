package com.frostbyte.identityshield.browser

import android.annotation.SuppressLint
import android.webkit.CookieManager
import android.webkit.WebSettings
import android.webkit.WebStorage
import android.webkit.WebView
import com.frostbyte.identityshield.core.PrivacyPolicy
import com.frostbyte.identityshield.identity.PrivacySettings
import com.frostbyte.identityshield.profiles.Profile

/** WebView settings and session cleanup for this app's private browser. */
object WebViewSettings {
    @SuppressLint("SetJavaScriptEnabled")
    fun apply(
        web: WebView,
        profile: Profile,
        privacy: PrivacySettings,
        geolocationEnabled: Boolean = false
    ) {
        web.settings.apply {
            javaScriptEnabled = profile.javaScriptEnabled
            domStorageEnabled = true
            userAgentString = profile.userAgent.takeIf { it.isNotBlank() }
            cacheMode = WebSettings.LOAD_NO_CACHE
            setGeolocationEnabled(geolocationEnabled)
            allowFileAccess = false
            allowContentAccess = false
            allowFileAccessFromFileURLs = false
            allowUniversalAccessFromFileURLs = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(false)
            mediaPlaybackRequiresUserGesture = true
            safeBrowsingEnabled = true
            savePassword = false
            databaseEnabled = false
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(web, !PrivacyPolicy.BLOCK_THIRD_PARTY_COOKIES)
    }

    /** Clears data before the next navigation; callback runs after cookie removal completes. */
    fun clearAll(web: WebView, onComplete: () -> Unit = {}) {
        web.clearCache(true)
        web.clearHistory()
        web.clearFormData()
        WebStorage.getInstance().deleteAllData()
        val cookies = CookieManager.getInstance()
        cookies.removeAllCookies {
            cookies.flush()
            onComplete()
        }
    }
}
