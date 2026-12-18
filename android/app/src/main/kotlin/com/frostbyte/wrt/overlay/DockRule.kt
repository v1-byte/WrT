package com.frostbyte.wrt.overlay

/** Aturan tampil tombol AI melayang. Logika murni, supaya bisa diuji tanpa perangkat. */
internal object DockRule {
    /** Kapsul W ENGINE beserta kolomnya hanya tampil di luar WRT. Di dalam WRT disembunyikan seluruhnya. */
    fun capsuleVisible(appInForeground: Boolean): Boolean = !appInForeground

    /**
     * Tombol AI melayang tampil hanya bila AI menyala dan WRT tidak di depan. Di dalam WRT AI dibuka
     * lewat orb AI di kanan layar (AICC ada di sheet Kopilot-nya), jadi tombol melayangnya tidak perlu.
     */
    fun visible(aiEnabled: Boolean, appInForeground: Boolean): Boolean =
        aiEnabled && !appInForeground

    /**
     * Tab pemilih profil [Kopilot | AICC] di header menu AI. Di luar WRT hanya ada satu pintu, yaitu AICC
     * (ketuk tombol → PIN → chat), jadi tab Kopilot disembunyikan. Di dalam WRT AICC dibuka dari orb AI dan
     * Kopilot ada di aplikasinya, jadi tab tetap tampil supaya bisa pindah profil.
     */
    fun kopilotTabVisible(appInForeground: Boolean): Boolean = appInForeground

    /** Hasil mengetuk tombol AICC. */
    enum class Tap {
        /** PIN, pengaturan, atau chat AICC sedang terbuka: tutup. Sesi berakhir, ketukan berikutnya meminta PIN lagi. */
        CLOSE,

        /** Belum ada yang tampil tetapi sesi AICC masih terbuka (PIN sudah benar): langsung ke chat. */
        OPEN_CHAT,

        /** Sesi baru: minta PIN (buat PIN bila belum ada). PIN benar → chat. */
        ASK_PIN,
    }

    /** Alur tombol AICC: ketuk → PIN → chat. Tidak pernah membuka Kopilot atau layar pilihan profil. */
    fun tap(drawerShowing: Boolean, chatShowing: Boolean, sessionOpen: Boolean): Tap = when {
        drawerShowing || chatShowing -> Tap.CLOSE
        sessionOpen -> Tap.OPEN_CHAT
        else -> Tap.ASK_PIN
    }
}
