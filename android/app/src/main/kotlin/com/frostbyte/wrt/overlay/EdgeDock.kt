package com.frostbyte.wrt.overlay

/** Aturan kotak W Engine di tepi layar. Murni, bisa diuji tanpa HP. */
internal object EdgeDock {
    /** Sisi kotak (dp). Luasnya setara tombol bulat 48 dp sebelumnya, tetapi bentuknya kotak. */
    const val SIZE_DP = 40

    /** Kebulatan sudut kotak (dp). */
    const val CORNER_DP = 14

    /** Jarak isi (lambang W) ke tepi kotak (dp). */
    const val PAD_DP = 5

    /**
     * Posisi tetap di tepi kanan: tinggi kotak sebagai pecahan dari sisa tinggi layar
     * (0 = paling atas, 1 = paling bawah, 0,5 = tepat di tengah). Ubah angka ini bila ingin lebih atas atau bawah.
     */
    const val FIXED_Y_FRACTION = 0.5f

    fun clampY(y: Int, screenH: Int, size: Int) = y.coerceIn(0, maxOf(0, screenH - size))

    /** Jarak dari atas area pakai ke kotak. Selalu sama untuk tinggi layar yang sama, tidak pernah keluar layar. */
    fun fixedY(screenH: Int, size: Int): Int =
        clampY(((screenH - size) * FIXED_Y_FRACTION).toInt(), screenH, size)
}
