package com.frostbyte.identityshield.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class WebUrlPolicyTest {
    @Test
    fun acceptsHttpAndHttpsAndTrimsInput() {
        assertEquals("https://example.com/path", WebUrlPolicy.normalize(" https://example.com/a/../path "))
        assertEquals("http://192.0.2.10:8080/", WebUrlPolicy.normalize("http://192.0.2.10:8080/"))
    }

    @Test
    fun rejectsNonWebSchemesAndMalformedAuthority() {
        assertNull(WebUrlPolicy.normalize("javascript:alert(1)"))
        assertNull(WebUrlPolicy.normalize("file:///etc/passwd"))
        assertNull(WebUrlPolicy.normalize("https:///missing-host"))
        assertNull(WebUrlPolicy.normalize("https://user:secret@example.com/"))
        assertNull(WebUrlPolicy.normalize("https://example.com:99999/"))
    }
}
