package com.frostbyte.identityshield.audit

import java.net.Inet6Address
import java.net.InetAddress

data class ProxyEndpoint(val host: String, val port: Int) {
    companion object {
        private val ipv6Pattern = Regex("^\\[([0-9A-Fa-f:.]+)]:(\\d{1,5})$")
        private val hostnamePattern = Regex("^([^:\\s/?#]+):(\\d{1,5})$")

        fun parse(value: String): ProxyEndpoint? {
            val input = value.trim()
            val ipv6Match = ipv6Pattern.matchEntire(input)
            val hostnameMatch = if (ipv6Match == null) hostnamePattern.matchEntire(input) else null
            if (ipv6Match == null && hostnameMatch == null) return null

            val host: String
            val portText: String
            if (ipv6Match != null) {
                host = ipv6Match.groupValues[1]
                portText = ipv6Match.groupValues[2]
                val address = runCatching { InetAddress.getByName(host) }.getOrNull()
                if (address !is Inet6Address) return null
            } else {
                host = hostnameMatch!!.groupValues[1]
                portText = hostnameMatch.groupValues[2]
                if (host.length > 253 || host.contains("..")) return null
                val labels = host.split('.')
                if (labels.any { label ->
                        label.isEmpty() || label.length > 63 || label.first() == '-' || label.last() == '-' ||
                            label.any { ch -> !ch.isLetterOrDigit() && ch != '-' }
                    }) return null
            }

            val port = portText.toIntOrNull() ?: return null
            if (port !in 1..65535) return null
            return ProxyEndpoint(host, port)
        }
    }
}
