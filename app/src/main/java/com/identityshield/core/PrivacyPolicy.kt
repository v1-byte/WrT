package com.frostbyte.identityshield.core

/** Non-overridable application privacy rules. These govern only this app's WebView. */
object PrivacyPolicy {
    const val BLOCK_WEB_RTC = true
    const val DENY_MEDIA_AND_GEOLOCATION = true
    const val BLOCK_THIRD_PARTY_COOKIES = true
    const val CLEAR_SESSION_ON_IDENTITY_CHANGE = true
    const val CLEAR_SESSION_ON_EXIT = true
    const val REQUIRE_DOCUMENT_START_GUARD_WHEN_JAVASCRIPT_ENABLED = true

    /** Never represent app-local browser settings as changes to Android or system networking. */
    const val IDENTITY_SCOPE = "webview"
}
