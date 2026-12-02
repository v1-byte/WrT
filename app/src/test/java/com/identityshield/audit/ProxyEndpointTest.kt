package com.frostbyte.identityshield.audit

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ProxyEndpointTest {
    @Test fun acceptsHostnameAndPort() {
        assertEquals(ProxyEndpoint("proxy.example.com", 8080), ProxyEndpoint.parse("proxy.example.com:8080"))
    }

    @Test fun acceptsBracketedIpv6() {
        assertEquals(ProxyEndpoint("2001:db8::1", 443), ProxyEndpoint.parse("[2001:db8::1]:443"))
    }

    @Test fun rejectsInvalidOrOutOfRangePorts() {
        assertNull(ProxyEndpoint.parse("proxy.example.com:0"))
        assertNull(ProxyEndpoint.parse("proxy.example.com:65536"))
        assertNull(ProxyEndpoint.parse("proxy.example.com:nope"))
    }

    @Test fun rejectsMalformedHostsAndUnbracketedIpv6() {
        assertNull(ProxyEndpoint.parse("bad..host:80"))
        assertNull(ProxyEndpoint.parse("bad.-host:80"))
        assertNull(ProxyEndpoint.parse("bad-.host:80"))
        assertNull(ProxyEndpoint.parse("[::::]:80"))
        assertNull(ProxyEndpoint.parse("2001:db8::1:443"))
        assertNull(ProxyEndpoint.parse("https://proxy.example.com:443"))
    }
}
