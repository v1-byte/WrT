package com.frostbyte.identityshield.identity

data class PrivacySettings(
    val blockThirdPartyCookies: Boolean = true,
    val clearDataOnExit: Boolean = true
)
