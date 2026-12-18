package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream

class ImportTextTest {
    private fun ok(r: ImportText.Result) = (r as ImportText.Result.Ok).text
    private fun fail(r: ImportText.Result) = (r as ImportText.Result.Fail).message

    @Test fun teksBiasaTerbaca() {
        assertEquals("a,b\n1,2", ok(ImportText.decode("a,b\n1,2".toByteArray())))
    }

    @Test fun penandaBomDibuang() {
        val bytes = byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte()) + "radio,mcc".toByteArray()
        assertEquals("radio,mcc", ok(ImportText.decode(bytes)))
    }

    @Test fun berkasKosongDitolak() {
        assertTrue(fail(ImportText.decode(ByteArray(0))).contains("kosong"))
        assertTrue(fail(ImportText.decode("  \n ".toByteArray())).contains("kosong"))
    }

    @Test fun berkasBinerDitolak() {
        val bin = byteArrayOf(0x50, 0x4B, 0x03, 0x04, 0x00, 0x01)
        assertTrue(fail(ImportText.decode(bin)).contains("bukan teks"))
    }

    @Test fun batasUkuranDiperiksaSambilMembaca() {
        val big = ByteArray(2_000) { 'a'.code.toByte() }
        assertTrue(fail(ImportText.read(ByteArrayInputStream(big), maxBytes = 1_000)).contains("terlalu besar"))
        assertEquals(2_000, ok(ImportText.read(ByteArrayInputStream(big), maxBytes = 2_000)).length)
    }

    @Test fun batasTepatDiterima() {
        val exact = ByteArray(1_000) { 'a'.code.toByte() }
        assertEquals(1_000, ok(ImportText.read(ByteArrayInputStream(exact), maxBytes = 1_000)).length)
    }
}
