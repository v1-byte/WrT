package com.frostbyte.wrt.overlay

/**
 * Kebijakan agen yang MURNI (tanpa Android): deteksi macet, susun ulang cara kerja, dan batas langkah
 * yang bisa diperpanjang. Dipakai [AiAgent] (Kotlin) dan dicerminkan persis oleh
 * lib/services/agent_core.dart (agen WRT Web / Droid di Flutter).
 *
 * Dua implementasi agen tidak boleh punya aturan yang berbeda. Angka, nama konstanta, dan penanda teks
 * di file ini DIJAGA SAMA oleh test/agent_parity_test.dart; ubah di satu sisi tanpa sisi lain = tes gagal.
 *
 * Susun ulang di sini bersifat ANJURAN ke model (petunjuk satu kali di prompt berikutnya), bukan
 * mengubah kartu rencana. Rencana dan cakupan yang disetujui pengguna tetap ditegakkan [AiAgent].
 */
object AgentPolicy {
    /** Aksi sama atau layar tak berubah sebanyak ini berturut-turut = macet. */
    const val STALL_REPEATS = 3

    /** Halaman bolak-balik di antara dua keadaan selama sekian putaran = macet. */
    const val CYCLE_REPEATS = 3

    /** Berapa kali agen boleh menyusun ulang cara kerja sebelum benar-benar berhenti. */
    const val MAX_RECOVERIES = 2

    /** Jawaban model tidak valid sebanyak ini berturut-turut = berhenti. */
    const val MAX_INVALID_REPLIES = 3

    /** Perpanjangan batas langkah: dilihat dari sekian langkah terakhir, minimal sekian yang maju. */
    const val EXTENSION_WINDOW = 4
    const val EXTENSION_MIN_PROGRESS = 3
    const val MAX_EXTENSIONS = 1
    const val FREE_EXTENSION = 10
    const val PRO_EXTENSION = 20

    /** Panjang rencana maksimal di kartu rencana. */
    const val PLAN_STEPS_FREE = 8
    const val PLAN_STEPS_PRO = 12

    fun planStepsFor(pro: Boolean): Int = if (pro) PLAN_STEPS_PRO else PLAN_STEPS_FREE

    fun extensionFor(pro: Boolean): Int = if (pro) PRO_EXTENSION else FREE_EXTENSION

    /**
     * Batas langkah boleh diperpanjang bila tugas masih maju: dari [EXTENSION_WINDOW] langkah terakhir,
     * minimal [EXTENSION_MIN_PROGRESS] berhasil dan mengubah keadaan. [recent] berurutan (terbaru di akhir).
     */
    fun canExtend(recent: List<Boolean>, extensionsUsed: Int): Boolean {
        if (extensionsUsed >= MAX_EXTENSIONS) return false
        val w = recent.takeLast(EXTENSION_WINDOW)
        return w.size >= EXTENSION_WINDOW && w.count { it } >= EXTENSION_MIN_PROGRESS
    }

    /**
     * Alasan berhenti bila agen tidak lagi maju, atau null bila masih wajar.
     * [actions] = aksi yang sudah dijalankan (urut); [pages] = sidik layar sebelum tiap aksi (sejajar).
     * - Aksi sama [stallRepeats] kali berturut dengan layar yang tidak berubah: berputar.
     * - Layar bolak-balik di antara dua keadaan selama [cycleRepeats] putaran: berputar.
     * Gulir yang masih mengubah layar tidak dianggap berputar.
     */
    fun detectStall(
        actions: List<String>,
        pages: List<Int>,
        stallRepeats: Int = STALL_REPEATS,
        cycleRepeats: Int = CYCLE_REPEATS,
    ): String? {
        val n = actions.size
        if (pages.size != n) return null

        if (n >= stallRepeats) {
            val last = actions[n - 1]
            var stalled = true
            for (i in n - stallRepeats until n) {
                if (actions[i] != last || pages[i] != pages[n - 1]) {
                    stalled = false
                    break
                }
            }
            if (stalled) return "Agen berputar: aksi yang sama diulang tanpa mengubah halaman."
        }

        val m = cycleRepeats * 2
        if (n >= m) {
            val start = n - m
            var alternating = pages[start] != pages[start + 1]
            var i = start + 2
            while (i < n && alternating) {
                if (pages[i] != pages[i - 2]) alternating = false
                i++
            }
            if (alternating) return "Agen bolak-balik di antara dua halaman yang sama."
        }
        return null
    }

    /** Petunjuk satu kali ke model saat macet. Penanda teksnya dijaga sama dengan versi Dart. */
    fun recoveryHint(reason: String, tried: List<String>, attempt: Int): String {
        val sb = StringBuilder("SUSUN ULANG CARA KERJA (percobaan $attempt dari $MAX_RECOVERIES): $reason\n")
        val uniq = tried.map { it.take(80) }.distinct().takeLast(4)
        if (uniq.isNotEmpty()) {
            sb.append("Cara yang sudah buntu, JANGAN diulang: ").append(uniq.joinToString("; ")).append('\n')
        }
        sb.append("Pilih jalur BERBEDA: elemen lain dengan arti serupa, gulir untuk menemukan target, ")
            .append("kembali (back) lalu mulai dari layar sebelumnya, atau open_app untuk memulai dari awal. ")
            .append("Rencana yang disetujui pengguna tetap berlaku: yang disusun ulang hanya CARA mengerjakannya, ")
            .append("bukan langkah baru di luar rencana. ")
        sb.append(
            if (attempt >= MAX_RECOVERIES) "Ini kesempatan terakhir: bila masih buntu, pakai ask atau done dan jelaskan hambatannya."
            else "Bila tidak ada jalur lain, pakai ask."
        )
        return sb.toString()
    }

    /** Pencatat susun ulang per tugas. Buat baru tiap tugas. */
    class Recovery {
        var used = 0
            private set

        /** Petunjuk untuk percobaan berikutnya, atau null bila jatah susun ulang habis (agen harus berhenti). */
        fun next(reason: String, tried: List<String>): String? {
            if (used >= MAX_RECOVERIES) return null
            used++
            return recoveryHint(reason, tried, used)
        }
    }
}
