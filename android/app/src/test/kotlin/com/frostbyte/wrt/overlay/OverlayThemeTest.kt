package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Tema W-Enggine di luar WRT: pemilihan gelap/terang dan keterbacaan warna menu pengaturan. */
class OverlayThemeTest {
    private val min = AiPanelInk.MIN_RATIO

    @Test fun unknownOrMissingModeFallsBackToWrt() {
        assertEquals(OverlayTheme.WRT, OverlayTheme.normalize(null))
        assertEquals(OverlayTheme.WRT, OverlayTheme.normalize(""))
        assertEquals(OverlayTheme.WRT, OverlayTheme.normalize("neon"))
        for (m in OverlayTheme.MODES) assertEquals(m, OverlayTheme.normalize(m))
    }

    @Test fun explicitModesIgnoreWrtAndSystem() {
        assertTrue(OverlayTheme.resolveDark(OverlayTheme.DARK, "light", false))
        assertFalse(OverlayTheme.resolveDark(OverlayTheme.LIGHT, "dark", true))
    }

    @Test fun systemModeFollowsAndroidOnly() {
        assertTrue(OverlayTheme.resolveDark(OverlayTheme.SYSTEM, "light", true))
        assertFalse(OverlayTheme.resolveDark(OverlayTheme.SYSTEM, "dark", false))
    }

    @Test fun wrtModeKeepsOldBehaviour() {
        assertTrue(OverlayTheme.resolveDark(OverlayTheme.WRT, "dark", false))
        assertFalse(OverlayTheme.resolveDark(OverlayTheme.WRT, "light", true))
        assertTrue(OverlayTheme.resolveDark(OverlayTheme.WRT, "system", true))
        assertFalse(OverlayTheme.resolveDark(OverlayTheme.WRT, null, false))
        // Pengaturan lama tanpa nilai tersimpan sama dengan WRT.
        assertTrue(OverlayTheme.resolveDark(null, "dark", false))
    }

    @Test fun everyModeHasLabelAndDescription() {
        for (m in OverlayTheme.MODES) {
            assertTrue(OverlayTheme.label(m).isNotBlank())
            assertTrue(OverlayTheme.describe(m).isNotBlank())
        }
    }

    private fun check(name: String, fg: Int, bg: Int) {
        val r = AiPanelInk.ratio(fg, bg)
        assertTrue("$name kontras $r < $min", r >= min)
    }

    @Test fun drawerTextIsReadableInBothThemes() {
        for (ink in listOf(OverlayTheme.DARK_INK, OverlayTheme.LIGHT_INK)) {
            val t = if (ink.dark) "gelap" else "terang"
            // Menu agak transparan: periksa di atas wallpaper hitam dan putih.
            for (w in listOf(0x000000, 0xFFFFFF)) {
                val panel = AiPanelInk.over(ink.bg, w)
                check("txt/panel $t", ink.txt, panel)
                check("muted/panel $t", ink.muted, panel)
            }
            check("txt/btn $t", ink.txt, ink.btn)
            check("muted/btn $t", ink.muted, ink.btn)
            check("txt/btnIn $t", ink.txt, ink.btnIn)
            check("muted/btnIn $t", ink.muted, ink.btnIn)
        }
    }

    @Test fun lightAccentTextIsReadable() {
        val ink = OverlayTheme.LIGHT_INK
        val accents = listOf(AiccColors.SAFE, AiccColors.WARN, AiccColors.DANGER, AiccColors.GOLD)
        for (a in accents) {
            val c = ink.accentText(a)
            check("aksen terang/panel", c, AiPanelInk.over(ink.bg, 0xFFFFFF))
            check("aksen terang/kartu", c, ink.btnIn)
        }
    }

    @Test fun darkAccentTextIsUnchanged() {
        val ink = OverlayTheme.DARK_INK
        for (a in listOf(AiccColors.SAFE, AiccColors.WARN, AiccColors.DANGER, AiccColors.GOLD)) {
            assertEquals(a, ink.accentText(a))
        }
    }

    @Test fun darkInkKeepsTheOriginalDrawerColours() {
        val d = OverlayTheme.DARK_INK
        assertEquals(0xF2221C18.toInt(), d.bg)
        assertEquals(0xFF3A2F27.toInt(), d.btn)
        assertEquals(0xFF4A3A2E.toInt(), d.btnIn)
        assertEquals(0xFF6D5340.toInt(), d.stroke)
        assertEquals(0xFFFFF3E0.toInt(), d.txt)
        assertEquals(0xFFD7BFA8.toInt(), d.muted)
    }

    // ---- Kapsul W-Enggine dan kolom rincinya ----

    @Test fun enginePaletteFollowsDarkFlag() {
        assertTrue(OverlayTheme.engine(true) === OverlayTheme.DARK_ENGINE)
        assertTrue(OverlayTheme.engine(false) === OverlayTheme.LIGHT_ENGINE)
        assertTrue(OverlayTheme.DARK_ENGINE.dark)
        assertFalse(OverlayTheme.LIGHT_ENGINE.dark)
    }

    @Test fun darkEngineKeepsTheOriginalCapsuleColours() {
        val d = OverlayTheme.DARK_ENGINE
        assertEquals(0xFFF2F4F8.toInt(), d.primary)
        assertEquals(0xFFA3ABB8.toInt(), d.muted)
        assertEquals(0xF0161A21.toInt(), d.bgTop)
        assertEquals(0xF00D1015.toInt(), d.bgBottom)
        assertEquals(0xF2101318.toInt(), d.card)
        assertEquals(0xFFFF8A1F.toInt(), d.orange)
    }

    @Test fun logoIsTintedWithEachThemesOwnColours() {
        // Logo asli: "Enggine" putih, "W" oranye. Di tema terang putih harus jadi warna teks gelap (terbaca di latar terang).
        val white = 0xFFFFFFFF.toInt()
        val orange = 0xFFFF8A1F.toInt()
        for (p in listOf(OverlayTheme.DARK_ENGINE, OverlayTheme.LIGHT_ENGINE)) {
            assertEquals(p.primary, LogoTint.tintPixel(white, p.primary, p.orange))
            assertEquals(p.orange, LogoTint.tintPixel(orange, p.primary, p.orange))
        }
        assertNotEquals(
            LogoTint.tintPixel(white, OverlayTheme.DARK_ENGINE.primary, OverlayTheme.DARK_ENGINE.orange),
            LogoTint.tintPixel(white, OverlayTheme.LIGHT_ENGINE.primary, OverlayTheme.LIGHT_ENGINE.orange),
        )
    }

    @Test fun engineTextAndStatusColoursAreReadableInBothThemes() {
        for (p in listOf(OverlayTheme.DARK_ENGINE, OverlayTheme.LIGHT_ENGINE)) {
            val t = if (p.dark) "gelap" else "terang"
            for (w in listOf(0x000000, 0xFFFFFF)) {
                for ((n, layer) in listOf("atas" to p.bgTop, "bawah" to p.bgBottom, "kartu" to p.card)) {
                    val bg = AiPanelInk.over(layer, w)
                    val colours = listOf(
                        "utama" to p.primary, "redup" to p.muted, "oranye" to p.orange,
                        "baik" to p.good, "sedang" to p.amber, "lemah" to p.red,
                        "offline" to p.gray, "tak diketahui" to p.unknown,
                    )
                    for ((cn, c) in colours) check("engine $t $cn/$n", c, bg)
                }
            }
        }
    }

    @Test fun toneFollowsSignalLevelInThePalette() {
        fun snap(level: Int, online: Boolean = true) = WEngineView.Snapshot("HP", "Wi-Fi", level, null, 0L, 0L, online)
        for (p in listOf(OverlayTheme.DARK_ENGINE, OverlayTheme.LIGHT_ENGINE)) {
            assertEquals(p.gray, WEngineView.toneFor(snap(3, online = false), p))
            assertEquals(p.unknown, WEngineView.toneFor(snap(-1), p))
            assertEquals(p.good, WEngineView.toneFor(snap(4), p))
            assertEquals(p.good, WEngineView.toneFor(snap(3), p))
            assertEquals(p.amber, WEngineView.toneFor(snap(2), p))
            assertEquals(p.red, WEngineView.toneFor(snap(1), p))
        }
        // Tanpa palet: warna lama (gelap).
        assertEquals(OverlayTheme.DARK_ENGINE.good, WEngineView.toneFor(snap(4)))
    }

    @Test fun selectedThemeButtonIsReadableInBothThemes() {
        // Pilihan aktif di baris tema kolom W-Enggine: teks putih di atas oranye tua.
        check("pilihan aktif", OverlayTheme.SELECTED_TEXT, OverlayTheme.SELECTED_FILL)
    }

    @Test fun inactiveThemeButtonsAreReadableInBothThemes() {
        for (p in listOf(OverlayTheme.DARK_ENGINE, OverlayTheme.LIGHT_ENGINE)) {
            for (w in listOf(0x000000, 0xFFFFFF)) {
                val card = AiPanelInk.over(p.card, w)
                val pill = AiPanelInk.over(p.pillFill, card)
                check("tema tak aktif ${p.dark}", p.primary, pill)
                check("keterangan tema ${p.dark}", p.muted, card)
            }
        }
    }
}
