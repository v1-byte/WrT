package com.frostbyte.wrt.overlay

/** Kotak kolom W Engine saat terbuka, dalam piksel, relatif ke area pakai layar (di luar status bar dan bilah navigasi). */
internal data class PanelBox(val left: Int, val top: Int, val right: Int, val bottom: Int) {
    val width: Int get() = right - left
    val height: Int get() = bottom - top
}

/** Bagian kolom yang disentuh: delapan titik tarik ala crop, atau bagian tengah untuk memindahkan kolom. */
internal enum class PanelHandle { LEFT, TOP, RIGHT, BOTTOM, TOP_LEFT, TOP_RIGHT, BOTTOM_LEFT, BOTTOM_RIGHT, MOVE }

/**
 * Aturan ukuran dan posisi kolom W Engine yang bisa diatur seperti crop: tarik tepi untuk mengubah satu sisi,
 * tarik sudut untuk dua sisi, tarik bagian tengah untuk memindahkan. Logika murni (tanpa Android), supaya bisa
 * diuji tanpa perangkat.
 */
internal object PanelBounds {
    /**
     * Batas terkecil kolom (dp). Tinggi 220 menjamin kepala kolom, tombol AICC, dan baris "Pengaturan / Tutup"
     * selalu muat (dengan sedikit ruang daftar); lebih kecil dari itu tombol bawah terpotong dan "Pengaturan"
     * tak bisa dijangkau lagi. Lebar 260 = lebar isi kepala kolom (sinyal, nama, dBm, kecepatan) tanpa bertumpuk.
     */
    const val MIN_W_DP = 260
    const val MIN_H_DP = 220

    /** Ukuran awal (dp) sebelum pengguna mengaturnya sendiri; dibatasi pecahan layar. */
    const val DEFAULT_W_DP = 320
    const val DEFAULT_H_DP = 380

    /** Nilai [v] dipaksa ke [lo]..[hi]; bila rentang terbalik (layar sangat kecil) kembali ke [lo]. */
    private fun clamp(v: Int, lo: Int, hi: Int): Int = if (hi < lo) lo else v.coerceIn(lo, hi)

    /** Ukuran awal: di tengah atas, selebar [DEFAULT_W_DP] dan setinggi [DEFAULT_H_DP], tidak melebihi layar. */
    fun defaultBox(screenW: Int, screenH: Int, density: Float, topMargin: Int): PanelBox {
        val w = minOf((DEFAULT_W_DP * density).toInt(), (screenW * 0.94f).toInt())
        val h = minOf((DEFAULT_H_DP * density).toInt(), (screenH * 0.62f).toInt())
        val left = (screenW - w) / 2
        return fit(
            PanelBox(left, topMargin, left + w, topMargin + h),
            screenW, screenH, (MIN_W_DP * density).toInt(), (MIN_H_DP * density).toInt()
        )
    }

    /**
     * Pas ke layar: tidak lebih kecil dari batas terkecil, tidak lebih besar dari layar, dan seluruhnya di dalam
     * layar. Dipakai setelah layar diputar atau ukuran layar berubah.
     */
    fun fit(box: PanelBox, screenW: Int, screenH: Int, minW: Int, minH: Int): PanelBox {
        val w = clamp(box.width, minOf(minW, screenW), screenW)
        val h = clamp(box.height, minOf(minH, screenH), screenH)
        val x = clamp(box.left, 0, screenW - w)
        val y = clamp(box.top, 0, screenH - h)
        return PanelBox(x, y, x + w, y + h)
    }

    /**
     * Hasil menarik [handle] sejauh ([dx], [dy]) dari kotak awal [start] (selisih total sejak jari menyentuh,
     * bukan selisih per gerakan, supaya tidak melenceng). Ukuran tidak turun di bawah batas terkecil dan kotak
     * tidak keluar dari layar.
     */
    fun drag(
        start: PanelBox, handle: PanelHandle, dx: Int, dy: Int,
        screenW: Int, screenH: Int, minW: Int, minH: Int,
    ): PanelBox {
        if (handle == PanelHandle.MOVE) {
            val x = clamp(start.left + dx, 0, screenW - start.width)
            val y = clamp(start.top + dy, 0, screenH - start.height)
            return PanelBox(x, y, x + start.width, y + start.height)
        }
        val mw = minOf(minW, screenW)
        val mh = minOf(minH, screenH)
        val moveL = handle == PanelHandle.LEFT || handle == PanelHandle.TOP_LEFT || handle == PanelHandle.BOTTOM_LEFT
        val moveR = handle == PanelHandle.RIGHT || handle == PanelHandle.TOP_RIGHT || handle == PanelHandle.BOTTOM_RIGHT
        val moveT = handle == PanelHandle.TOP || handle == PanelHandle.TOP_LEFT || handle == PanelHandle.TOP_RIGHT
        val moveB = handle == PanelHandle.BOTTOM || handle == PanelHandle.BOTTOM_LEFT || handle == PanelHandle.BOTTOM_RIGHT
        val l = if (moveL) clamp(start.left + dx, 0, start.right - mw) else start.left
        val r = if (moveR) clamp(start.right + dx, start.left + mw, screenW) else start.right
        val t = if (moveT) clamp(start.top + dy, 0, start.bottom - mh) else start.top
        val b = if (moveB) clamp(start.bottom + dy, start.top + mh, screenH) else start.bottom
        return PanelBox(l, t, r, b)
    }

    /**
     * Bagian mana yang disentuh pada titik ([x], [y]) di dalam kotak selebar [w] dan setinggi [h].
     * [slop] = lebar zona tepi (px); zona sudut dibuat lebih besar supaya mudah dikenai jari.
     */
    fun hit(x: Float, y: Float, w: Float, h: Float, slop: Float): PanelHandle {
        val c = slop * 1.6f
        val cornerL = x <= c
        val cornerR = x >= w - c
        val cornerT = y <= c
        val cornerB = y >= h - c
        if ((cornerL || cornerR) && (cornerT || cornerB)) {
            return when {
                cornerT && cornerL -> PanelHandle.TOP_LEFT
                cornerT && cornerR -> PanelHandle.TOP_RIGHT
                cornerB && cornerL -> PanelHandle.BOTTOM_LEFT
                else -> PanelHandle.BOTTOM_RIGHT
            }
        }
        return when {
            x <= slop -> PanelHandle.LEFT
            x >= w - slop -> PanelHandle.RIGHT
            y <= slop -> PanelHandle.TOP
            y >= h - slop -> PanelHandle.BOTTOM
            else -> PanelHandle.MOVE
        }
    }

    /** Simpan/baca kotak sebagai teks "l,t,r,b" (dp). Mengembalikan null bila teks rusak. */
    fun encode(l: Int, t: Int, r: Int, b: Int): String = "$l,$t,$r,$b"

    fun decode(s: String?): IntArray? {
        val p = s?.split(',')?.mapNotNull { it.trim().toIntOrNull() } ?: return null
        if (p.size != 4 || p[2] <= p[0] || p[3] <= p[1]) return null
        return intArrayOf(p[0], p[1], p[2], p[3])
    }
}
