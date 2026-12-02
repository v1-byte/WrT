package com.frostbyte.identityshield.audit

import java.net.Inet6Address
import java.net.InetAddress
import java.io.Reader

/** Accepts only literal IPv4/IPv6 address text returned by the IP-check endpoint. */
object IpAddressValidator {
    fun readAndNormalize(reader: Reader): String? {
        val buffer = StringBuilder()
        while (true) {
            val next = reader.read()
            if (next == -1) break
            if (buffer.length >= 64) return null
            buffer.append(next.toChar())
        }
        return normalize(buffer.toString())
    }

    fun normalize(value: String): String? {
        val text = value.trim()
        if (text.isEmpty() || text.length > 64) return null
        if (text.contains(':')) {
            if (!text.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' || it == ':' }) return null
            val address = runCatching { InetAddress.getByName(text) }.getOrNull()
            return if (address is Inet6Address) text.lowercase() else null
        }
        val parts = text.split('.')
        if (parts.size != 4) return null
        if (parts.any { part ->
                part.isEmpty() || part.length > 3 || (part.length > 1 && part.startsWith('0')) ||
                    part.any { it !in '0'..'9' } || part.toIntOrNull()?.let { it !in 0..255 } != false
            }) return null
        return parts.joinToString(".")
    }
}
