package com.frostbyte.identityshield.core

import java.net.URI

/** Canonicalizes only network web URLs; rejects custom schemes, credentials, and invalid ports. */
object WebUrlPolicy {
    fun normalize(value: String): String? = runCatching {
        val uri = URI(value.trim())
        val scheme = uri.scheme?.lowercase() ?: return null
        if (scheme != "http" && scheme != "https") return null
        if (uri.host.isNullOrBlank() || uri.rawUserInfo != null) return null
        if (uri.port !in -1..65535) return null
        uri.normalize().toASCIIString()
    }.getOrNull()
}
