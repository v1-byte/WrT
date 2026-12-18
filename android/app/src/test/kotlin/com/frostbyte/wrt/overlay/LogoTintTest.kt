package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LogoTintTest {
    private val darkInk = 0xFFF2F4F8.toInt()
    private val lightInk = 0xFF1F1812.toInt()
    private val darkOrange = 0xFFFF8A1F.toInt()
    private val lightOrange = 0xFFA83E00.toInt()

    @Test fun whiteBecomesThePaletteInkAndOrangeBecomesThePaletteAccent() {
        val white = 0xFFFFFFFF.toInt()
        val orange = 0xFFFF8A1F.toInt()
        assertEquals(darkInk, LogoTint.tintPixel(white, darkInk, darkOrange))
        assertEquals(lightInk, LogoTint.tintPixel(white, lightInk, lightOrange))
        assertEquals(darkOrange, LogoTint.tintPixel(orange, darkInk, darkOrange))
        assertEquals(lightOrange, LogoTint.tintPixel(orange, lightInk, lightOrange))
    }

    @Test fun alphaIsKeptSoSoftEdgesStaySoft() {
        val halfWhite = 0x80FFFFFF.toInt()
        val out = LogoTint.tintPixel(halfWhite, lightInk, lightOrange)
        assertEquals(0x80, out ushr 24)
        assertEquals(lightInk and 0x00FFFFFF, out and 0x00FFFFFF)
        assertEquals(0, LogoTint.tintPixel(0x00FFFFFF, lightInk, lightOrange))
    }

    @Test fun inBetweenEdgeColoursBlendBetweenInkAndAccent() {
        // Tepi huruf yang berbaur putih-oranye tidak boleh melompat: hasilnya di antara dua warna tujuan.
        val mix = 0xFFFFC48F.toInt()
        val w = LogoTint.accentWeight(mix)
        assertTrue(w > 0f && w < 1f)
        val out = LogoTint.tintPixel(mix, lightInk, lightOrange)
        val r = (out shr 16) and 0xFF
        assertTrue(r > ((lightOrange shr 16) and 0xFF).coerceAtMost((lightInk shr 16) and 0xFF) - 1)
        assertTrue(r < ((lightOrange shr 16) and 0xFF).coerceAtLeast((lightInk shr 16) and 0xFF) + 1)
    }

    @Test fun tintMapsWholeArraysAndKeepsLength() {
        val src = intArrayOf(0xFFFFFFFF.toInt(), 0xFFFF8A1F.toInt(), 0x00000000)
        val out = LogoTint.tint(src, lightInk, lightOrange)
        assertEquals(3, out.size)
        assertEquals(lightInk, out[0])
        assertEquals(lightOrange, out[1])
        assertEquals(0, out[2])
    }
}
