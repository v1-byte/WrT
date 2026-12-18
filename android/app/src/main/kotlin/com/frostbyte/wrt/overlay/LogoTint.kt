package com.frostbyte.wrt.overlay

/**
 * Pewarna ulang logo W-Enggine supaya logonya tampil di tema apa pun.
 *
 * Gambar logo (res/drawable-nodpi/w_engine_logo.webp) hanya punya dua keluarga warna: "W" oranye dan
 * "Enggine" beserta garis bawahnya putih. Tiap piksel dipetakan ke warna palet yang berlaku:
 * keluarga putih menjadi warna teks utama palet, keluarga oranye menjadi oranye palet. Alfa (tepi halus) tidak diubah.
 * Dipisah dari Android supaya bisa diuji tanpa perangkat.
 */
internal object LogoTint {
    /** Selisih merah-biru piksel oranye asli (±200); selisih sebesar ini atau lebih dihitung penuh oranye. */
    private const val ACCENT_SPAN = 180f

    /** 0 = keluarga putih/netral, 1 = oranye penuh; nilai antara untuk tepi huruf yang berbaur. */
    fun accentWeight(argb: Int): Float {
        val r = (argb shr 16) and 0xFF
        val b = argb and 0xFF
        return ((r - b) / ACCENT_SPAN).coerceIn(0f, 1f)
    }

    /** Satu piksel: warna dicampur dari [neutral] ke [accent] menurut [accentWeight]; alfa asli dipertahankan. */
    fun tintPixel(argb: Int, neutral: Int, accent: Int): Int {
        val a = argb ushr 24
        if (a == 0) return 0
        val t = accentWeight(argb)
        fun ch(shift: Int): Int {
            val n = (neutral shr shift) and 0xFF
            val c = (accent shr shift) and 0xFF
            return Math.round(n + (c - n) * t).coerceIn(0, 255)
        }
        return (a shl 24) or (ch(16) shl 16) or (ch(8) shl 8) or ch(0)
    }

    fun tint(src: IntArray, neutral: Int, accent: Int): IntArray =
        IntArray(src.size) { tintPixel(src[it], neutral, accent) }
}
