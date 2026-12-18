package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ScreenRedactorTest {
    private val jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U"

    @Test fun otpDenganKataPemicu() {
        assertEquals("Kode OTP Anda: ${ScreenRedactor.OTP}", ScreenRedactor.redact("Kode OTP Anda: 482913"))
        assertEquals("Your verification code is ${ScreenRedactor.OTP}", ScreenRedactor.redact("Your verification code is 482913"))
        assertTrue(ScreenRedactor.redact("PIN 1234").contains(ScreenRedactor.OTP))
        assertTrue(ScreenRedactor.redact("CVV: 123").contains(ScreenRedactor.OTP))
    }

    @Test fun otpDiNodeTerpisah() {
        val out = ScreenRedactor.redactScreen("teks: Kode OTP\n[3] tombol \"Kirim\"\nteks: Kode keamanan\nteks: 482 913")
        assertFalse(out.contains("482"))
        assertTrue(out.contains("[3] tombol \"Kirim\""))
        val out2 = ScreenRedactor.redactScreen("teks: Kode verifikasi\nteks: 482913")
        assertEquals("teks: Kode verifikasi\nteks: ${ScreenRedactor.OTP}", out2)
    }

    @Test fun barisJanganBagikan() {
        val out = ScreenRedactor.redact("Jangan bagikan kode 482913 kepada siapa pun")
        assertFalse(out.contains("482913"))
    }

    @Test fun kartuHanyaBilaLolosLuhn() {
        assertEquals(ScreenRedactor.CARD, ScreenRedactor.redact("4111 1111 1111 1111"))
        assertEquals(ScreenRedactor.CARD, ScreenRedactor.redact("4111-1111-1111-1111"))
        assertEquals("1234 5678 9012 3456", ScreenRedactor.redact("1234 5678 9012 3456"))
        assertEquals("0000000000000", ScreenRedactor.redact("0000000000000"))
    }

    @Test fun tokenDanKunci() {
        assertEquals(ScreenRedactor.TOKEN, ScreenRedactor.redact(jwt))
        assertEquals("Authorization: Bearer ${ScreenRedactor.SECRET}", ScreenRedactor.redact("Authorization: Bearer abcdefghijklmnop"))
        assertEquals(ScreenRedactor.TOKEN, ScreenRedactor.redact("sk-abcdefghijklmnopqrstuvwx"))
        assertEquals(ScreenRedactor.TOKEN, ScreenRedactor.redact("AKIAABCDEFGHIJKLMNOP"))
        assertEquals("API key: ${ScreenRedactor.SECRET}", ScreenRedactor.redact("API key: Zx9Qw3Er7Ty1Ui5Op"))
        assertEquals(ScreenRedactor.TOKEN, ScreenRedactor.redact("Zx9Qw3Er7Ty1Ui5Op2As8Df4Gh6Jk0LmNb"))
    }

    @Test fun rekeningDanIban() {
        assertEquals("No. rekening: ${ScreenRedactor.SECRET}", ScreenRedactor.redact("No. rekening: 1234567890123"))
        assertEquals(ScreenRedactor.SECRET, ScreenRedactor.redact("GB82 WEST 1234 5698 7654 32"))
        assertEquals("AB12 CD34", ScreenRedactor.redact("AB12 CD34"))
    }

    @Test fun parameterUrl() {
        assertEquals(
            "https://x.test/cb?access_token=${ScreenRedactor.SECRET}&lang=id",
            ScreenRedactor.redactUrl("https://x.test/cb?access_token=abc123&lang=id"),
        )
    }

    @Test fun teksBiasaTidakDisentuh() {
        for (v in listOf(
            "Masuk", "Kirim pesan ke Budi", "Total 2 item, Rp 150.000", "Pukul 12.30, 14 Desember 2026",
            "Versi 1.30.0 (build 54)", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            "123e4567-e89b-12d3-a456-426614174000", "https://example.test/path/to/page",
            "Ketuk untuk membuka kunci", "Tab 3 dari 8",
        )) assertEquals(v, ScreenRedactor.redact(v))
    }

    @Test fun nomorElemenDipertahankan() {
        assertEquals("[12] tombol \"Kirim\"", ScreenRedactor.redactLine("[12] tombol \"Kirim\""))
        val out = ScreenRedactor.redactLine("[7] teks: Kode OTP: 482913")
        assertTrue(out.startsWith("[7] "))
        assertFalse(out.contains("482913"))
    }

    @Test fun hitunganTanpaIsi() {
        val r = ScreenRedactor.redactCounted("OTP 482913 dan kartu 4111 1111 1111 1111")
        assertEquals(2, r.hits)
        assertFalse(r.text.contains("4111"))
    }
}
