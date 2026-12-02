package com.frostbyte.identityshield.audit

import java.io.StringReader
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class IpAddressValidatorTest {
    @Test
    fun acceptsLiteralIpv4AndIpv6() {
        assertEquals("203.0.113.7", IpAddressValidator.normalize("203.0.113.7\n"))
        assertEquals("2001:db8::1", IpAddressValidator.normalize("2001:DB8::1"))
    }

    @Test
    fun rejectsMalformedOrNonAddressContent() {
        assertNull(IpAddressValidator.normalize("999.1.2.3"))
        assertNull(IpAddressValidator.normalize("not-an-ip"))
        assertNull(IpAddressValidator.normalize("203.0.113.7<script>"))
        assertNull(IpAddressValidator.normalize("1:2:3"))
    }

    @Test
    fun responseReaderRejectsOversizedBodies() {
        assertNull(IpAddressValidator.readAndNormalize(StringReader("203.0.113.7" + "x".repeat(100))))
    }
}
