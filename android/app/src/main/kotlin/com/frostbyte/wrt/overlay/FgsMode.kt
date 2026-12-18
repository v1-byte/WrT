package com.frostbyte.wrt.overlay

/**
 * Jenis foreground service untuk [OverlayService]. Bagian ini murni (tanpa API Android) supaya aturannya
 * bisa diuji lewat JVM.
 *
 * Mengapa perlu: Android hanya mengizinkan layanan membaca lokasi saat aplikasinya tidak tampil bila layanan itu
 * foreground service bertipe `location`. Pengukuran EME harus tetap jalan ketika overlay berada di atas aplikasi lain.
 * Tipe `location` TIDAK dipasang terus-menerus: di Android 14+ memasangnya tanpa izin lokasi melempar SecurityException,
 * dan WRT tidak perlu melacak lokasi saat tidak mengukur. Jadi tipenya dinaikkan hanya selama pengukuran berjalan
 * dan diturunkan lagi saat berhenti.
 *
 * Nilai konstanta disalin dari android.content.pm.ServiceInfo supaya berkas ini tidak bergantung pada Android.
 */
internal object FgsMode {
    const val TYPE_LOCATION = 0x00000008
    const val TYPE_SPECIAL_USE = 0x40000000

    /**
     * Tipe yang dikirim ke `startForeground(id, notif, type)`. Null berarti pakai versi dua argumen
     * (Android 9 ke bawah tidak mengenal tipe; Android 10-13 tanpa pengukuran memakai tipe dari manifest).
     */
    fun typeFor(sdk: Int, measuring: Boolean): Int? = when {
        sdk < 29 -> null
        sdk < 34 -> if (measuring) TYPE_LOCATION else null
        else -> if (measuring) TYPE_SPECIAL_USE or TYPE_LOCATION else TYPE_SPECIAL_USE
    }

    fun notificationText(measuring: Boolean): String =
        if (measuring) "Mengukur sinyal EME (lokasi aktif)" else "W Engine aktif"

    /** Pesan bila sistem menolak menaikkan tipe: pengukuran tetap jalan, tetapi hanya selama WRT terlihat. */
    const val DENIED_NOTE =
        "Android menolak pengukuran di latar belakang. Pengukuran tetap jalan selama peta terlihat; " +
            "buka WRT lalu ketuk Mulai ukur lagi bila ingin mencoba kembali."
}
