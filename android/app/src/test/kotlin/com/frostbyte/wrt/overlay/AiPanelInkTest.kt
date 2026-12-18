package com.frostbyte.wrt.overlay

import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Kontras teks panel AI di atas wallpaper terburuk (hitam, putih, abu-abu, oranye muda, biru tua), dengan
 * alfa kartu saat agen bekerja. Gagal bila ada pasangan warna yang turun di bawah 4,5:1.
 */
class AiPanelInkTest {
    private val min = AiPanelInk.MIN_RATIO
    private val a = AiPanelInk.RUN_ALPHA

    private fun check(name: String, fg: Int, vararg layers: Int) {
        val r = AiPanelInk.worstCase(fg, a, *layers)
        assertTrue("$name kontras $r < $min", r >= min)
    }

    @Test fun darkSecondaryTextIsReadable() {
        val white = 0xFFFFFFFF.toInt()
        for (bg in listOf(AiPanelInk.DARK_BG_TOP, AiPanelInk.DARK_BG_BOTTOM)) {
            check("teks gelap/panel", white, bg)
            check("subText gelap/panel", AiPanelInk.DARK_SUB, bg)
            check("subText gelap/chip", AiPanelInk.DARK_SUB, bg, AiPanelInk.DARK_CHIP)
            check("hint gelap/input", AiPanelInk.DARK_HINT, bg, AiPanelInk.DARK_INPUT)
            check("subText gelap/kartu persetujuan", AiPanelInk.DARK_SUB, bg, 0xFF3A2D66.toInt())
            check("subText gelap/kartu AICC", AiPanelInk.DARK_SUB, bg, 0xFF3A2410.toInt())
        }
    }

    @Test fun lightSecondaryTextIsReadable() {
        val ink = 0xFF16161A.toInt()
        for (bg in listOf(AiPanelInk.LIGHT_BG_TOP, AiPanelInk.LIGHT_BG_BOTTOM)) {
            check("teks terang/panel", ink, bg)
            check("subText terang/panel", AiPanelInk.LIGHT_SUB, bg)
            check("subText terang/chip", AiPanelInk.LIGHT_SUB, bg, AiPanelInk.LIGHT_CHIP)
            check("hint terang/input", AiPanelInk.LIGHT_HINT, bg, AiPanelInk.LIGHT_INPUT)
            check("subText terang/kartu persetujuan", AiPanelInk.LIGHT_SUB, bg, 0xFFE3DAFB.toInt())
            check("subText terang/kartu AICC", AiPanelInk.LIGHT_SUB, bg, 0xFFFFE6C9.toInt())
        }
    }

    @Test fun ratioMatchesKnownValues() {
        assertTrue(AiPanelInk.ratio(0xFFFFFF, 0x000000) > 20.9)
        assertTrue(AiPanelInk.ratio(0x777777, 0x777777) < 1.01)
    }
}

class MotionPrefTest {
    @Test fun zeroScaleMeansReducedMotion() {
        assertTrue(MotionPref.isReducedScale(0f))
        assertTrue(!MotionPref.isReducedScale(1f))
        assertTrue(!MotionPref.isReducedScale(0.5f))
    }
}
