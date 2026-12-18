package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MemoryScrubTest {
    @Test fun apiKeysAndTokensAreMasked() {
        val s = MemoryScrub.scrub("kunci saya sk-abcdefghijklmnop1234 dan AIzaSyA1234567890abcdefghij")
        assertFalse(s.contains("sk-abcdef"))
        assertFalse(s.contains("AIzaSy"))
        assertTrue(s.contains("[disamarkan:kunci]"))
    }

    @Test fun bearerAndJwtAreMasked() {
        val jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.abcDEF123456"
        assertFalse(MemoryScrub.scrub("token $jwt").contains("eyJhbGci"))
        assertFalse(MemoryScrub.scrub("Authorization: Bearer abcdefghijklmnop1234").contains("abcdefghijkl"))
    }

    @Test fun luhnValidCardIsMaskedButRandomDigitsAreNot() {
        assertTrue(MemoryScrub.scrub("kartu 4111 1111 1111 1111 ya").contains("[disamarkan:kartu]"))
        assertEquals("nomor 1234567890123 biasa", MemoryScrub.scrub("nomor 1234567890123 biasa"))
    }

    @Test fun luhnChecksKnownNumbers() {
        assertTrue(MemoryScrub.luhn("4111111111111111"))
        assertFalse(MemoryScrub.luhn("4111111111111112"))
        assertFalse(MemoryScrub.luhn("411111111111")) // terlalu pendek
    }

    @Test fun otpAfterTriggerWordIsMaskedKeepingTheWord() {
        val s = MemoryScrub.scrub("kode OTP kamu adalah 482913, jangan bagikan")
        assertFalse(s.contains("482913"))
        assertTrue(s.contains("OTP"))
        assertTrue(s.contains(MemoryScrub.MARK))
    }

    @Test fun ordinaryTextAndShortNumbersAreUntouched() {
        val t = "Buka Chrome lalu cari resep nasi goreng untuk 4 orang, langkah ke 12"
        assertEquals(t, MemoryScrub.scrub(t))
    }

    @Test fun emptyStaysEmpty() {
        assertEquals("", MemoryScrub.scrub(""))
    }
}
