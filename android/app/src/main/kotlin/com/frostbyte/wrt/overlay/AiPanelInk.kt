package com.frostbyte.wrt.overlay

/**
 * Warna teks dan latar panel AI yang menentukan keterbacaan, dipisah supaya kontrasnya bisa diuji.
 *
 * Panel agak transparan (supaya layar di belakangnya tetap terlihat) dan saat agen bekerja seluruh kartu
 * diberi alfa [RUN_ALPHA]. Jadi kontras sebenarnya bergantung pada wallpaper di belakangnya. [worstCase]
 * menghitung kontras terendah di atas beberapa wallpaper ekstrem (hitam, putih, abu-abu, oranye muda, biru
 * tua); test memastikan teks biasa dan teks sekunder tetap minimal [MIN_RATIO] (WCAG AA, 4,5:1).
 */
internal object AiPanelInk {
    const val RUN_ALPHA = 0.94f
    const val MIN_RATIO = 4.5

    // Gelap
    const val DARK_BG_TOP = 0xE6161B26.toInt()
    const val DARK_BG_BOTTOM = 0xE60B0E14.toInt()
    const val DARK_SUB = 0xFFDCE2EC.toInt()
    const val DARK_HINT = 0xFFC4CCD8.toInt()
    const val DARK_CHIP = 0x26FFFFFF
    const val DARK_INPUT = 0x22FFFFFF

    // Terang
    const val LIGHT_BG_TOP = 0xE6FFFFFF.toInt()
    const val LIGHT_BG_BOTTOM = 0xE6F1EDE8.toInt()
    const val LIGHT_SUB = 0xFF3A3A42.toInt()
    const val LIGHT_HINT = 0xFF55555F.toInt()
    const val LIGHT_CHIP = 0x1A000000
    const val LIGHT_INPUT = 0x14000000

    private val WALLPAPERS = listOf(0x000000, 0xFFFFFF, 0x808080, 0xFFC878, 0x283CA0)

    private fun ch(c: Int, shift: Int) = (c shr shift) and 0xFF

    /** Campur [fg] (ARGB) di atas [bg] (RGB opak), hasil RGB opak. */
    fun over(fg: Int, bg: Int): Int {
        val a = ((fg ushr 24) and 0xFF) / 255.0
        fun mix(s: Int) = Math.round(a * ch(fg, s) + (1 - a) * ch(bg, s)).toInt()
        return (mix(16) shl 16) or (mix(8) shl 8) or mix(0)
    }

    private fun lin(v: Int): Double {
        val s = v / 255.0
        return if (s <= 0.03928) s / 12.92 else Math.pow((s + 0.055) / 1.055, 2.4)
    }

    private fun lum(c: Int) = 0.2126 * lin(ch(c, 16)) + 0.7152 * lin(ch(c, 8)) + 0.0722 * lin(ch(c, 0))

    fun ratio(a: Int, b: Int): Double {
        val la = lum(a)
        val lb = lum(b)
        return (maxOf(la, lb) + 0.05) / (minOf(la, lb) + 0.05)
    }

    /**
     * Kontras terendah teks [fg] (opak) di atas [layers] latar (panel lalu, opsional, kartu/chip di atasnya)
     * untuk semua wallpaper, dengan alfa kartu [frameAlpha] pada keduanya.
     */
    fun worstCase(fg: Int, frameAlpha: Float, vararg layers: Int): Double {
        var worst = Double.MAX_VALUE
        for (w in WALLPAPERS) {
            var bg = w
            for (l in layers) bg = over(l, bg)
            val fa = ((frameAlpha * 255).toInt() shl 24)
            val r = ratio(over((fg and 0xFFFFFF) or fa, w), over((bg and 0xFFFFFF) or fa, w))
            if (r < worst) worst = r
        }
        return worst
    }
}
