package com.frostbyte.wrt.overlay

/**
 * Keadaan layanan Aksesibilitas "WRT AI" dan aturan pemulihannya, bagian MURNI (tanpa Android).
 * Sambungan ke sistem ada di WrtAccessibilityService (companion).
 *
 * Tiga keadaan yang berbeda penanganannya:
 *  - [State.CONNECTED]: layanan hidup.
 *  - [State.STALE]: terdaftar di Pengaturan tetapi tidak tersambung. Biasanya setelah proses dimatikan sistem
 *    atau penghemat baterai. Sering pulih sendiri dalam beberapa detik, jadi agen menunggu dulu; bila tidak,
 *    cara memulihkan yang andal adalah mematikan lalu menyalakan lagi layanannya.
 *  - [State.OFF]: pengguna belum/sudah mematikan layanan. Menunggu tidak ada gunanya.
 */
object AccessHealth {
    enum class State { CONNECTED, STALE, OFF }

    /** Berapa lama agen menunggu layanan tersambung kembali sebelum menyerah. */
    const val RECONNECT_WAIT_MS = 15_000L

    /** Tunggu setelah dihidupkan ulang lewat izin pengaturan aman. */
    const val REVIVE_WAIT_MS = 8_000L

    /** Hidupkan ulang paling sering sekali per menit, paling banyak sekian kali per tugas. */
    const val REVIVE_MIN_GAP_MS = 60_000L
    const val MAX_REVIVES_PER_RUN = 2

    fun state(connected: Boolean, listedInSettings: Boolean): State = when {
        connected -> State.CONNECTED
        listedInSettings -> State.STALE
        else -> State.OFF
    }

    /** Menunggu hanya masuk akal bila layanan terdaftar tetapi terputus. */
    fun waitMs(state: State): Long = if (state == State.STALE) RECONNECT_WAIT_MS else 0L

    fun canRevive(hasSecureSettings: Boolean, now: Long, lastReviveAt: Long, revivesThisRun: Int): Boolean =
        hasSecureSettings && revivesThisRun < MAX_REVIVES_PER_RUN &&
            (lastReviveAt == 0L || now - lastReviveAt >= REVIVE_MIN_GAP_MS)

    /**
     * Pesan untuk pengguna. Diawali "🔒" supaya panel menampilkan tombol buka Aksesibilitas dan coba lagi.
     * String kosong bila layanan sehat.
     */
    fun message(state: State): String = when (state) {
        State.CONNECTED -> ""
        State.OFF ->
            "🔒 Layanan Aksesibilitas “WRT AI” belum aktif, jadi AI belum bisa menyentuh layar. " +
                "Buka Pengaturan Aksesibilitas, nyalakan “WRT AI”, lalu lanjutkan tugasnya."
        State.STALE ->
            "🔒 Layanan Aksesibilitas “WRT AI” terdaftar tetapi terputus, biasanya karena aplikasi dimatikan sistem " +
                "atau penghemat baterai. Matikan lalu nyalakan lagi “WRT AI” di Pengaturan Aksesibilitas, lalu lanjutkan. " +
                "Agar tidak berulang, izinkan WRT berjalan tanpa pembatasan baterai."
    }
}
