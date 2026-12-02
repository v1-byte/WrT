package com.frostbyte.identityshield.vpn

data class VpnConfig(
    val serverAddress: String = "",
    val dnsServers: List<String> = emptyList(),
    val allowIpv6: Boolean = false
)
