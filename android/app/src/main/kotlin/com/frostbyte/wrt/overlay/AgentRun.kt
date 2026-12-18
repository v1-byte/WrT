package com.frostbyte.wrt.overlay

import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Keadaan satu langkah agen di stepper: ⏳ berjalan, lalu ✅ berhasil, ❌ gagal, atau ⏭ dilewati. */
enum class StepState(val icon: String, val word: String) {
    RUNNING("⏳", "Berjalan"),
    DONE("✅", "Berhasil"),
    FAILED("❌", "Gagal"),
    SKIPPED("⏭", "Dilewati");

    val finished: Boolean get() = this != RUNNING

    companion object {
        fun fromIcon(icon: String): StepState? = values().firstOrNull { it.icon == icon }
    }
}

/** Satu langkah di stepper. Salinan tak berubah, aman dibaca thread tampilan. */
class RunStep(
    val n: Int,
    val title: String,
    val tierDot: String,
    val state: StepState,
    val note: String,
    val detail: String,
    /** Nama entri tong WRT yang dibuat langkah ini (cadangan). Kosong = tidak bisa diurungkan. */
    val undo: List<String> = emptyList(),
    val undone: Boolean = false,
) {
    val canUndo: Boolean get() = undo.isNotEmpty() && !undone

    /** Nama tingkat akses untuk dibaca bersama titik warnanya ("🟡 Ubah + cadangan"); kosong bila tanpa tingkat. */
    val tierName: String get() = when (tierDot) {
        "🟢" -> "Baca saja"
        "🟡" -> "Ubah + cadangan"
        "🔴" -> "Sistem"
        else -> ""
    }

    /** Langkah yang mengubah sesuatu: selesai dengan tingkat 🟡 atau 🔴. */
    val changed: Boolean get() = state == StepState.DONE && tierDot.isNotEmpty() && tierDot != "🟢"
}

/** Satu baris log langsung. Satu baris per aksi; ikonnya berubah saat aksi selesai. */
class RunLine(val time: String, val n: Int, val icon: String, val text: String) {
    /** Bentuk teks polos: "12:01:07 ✅ 3. Ketuk [4] ... → Diketuk". */
    fun plain(): String = buildString {
        append(time).append(' ')
        if (icon.isNotEmpty()) {
            append(icon).append(' ')
            // Kata status menyertai emoji: emoji tampil beda di tiap perangkat dan sering dibaca aneh.
            StepState.fromIcon(icon)?.let { append(it.word).append(" · ") }
        }
        if (n > 0) append(n).append(". ")
        append(text)
    }
}

/** Potret keadaan untuk digambar tampilan. Semua isinya salinan. */
class RunSnapshot(
    val total: Int,
    val current: Int,
    val steps: List<RunStep>,
    val lines: List<RunLine>,
) {
    val done: Int get() = steps.count { it.state == StepState.DONE }
    val failed: Int get() = steps.count { it.state == StepState.FAILED }
    val skipped: Int get() = steps.count { it.state == StepState.SKIPPED }

    /** Kalimat untuk pembaca layar: "Langkah 3 dari 8. Berhasil 2, gagal 1, dilewati 0." */
    val spoken: String get() = "$headline. Berhasil $done, gagal $failed, dilewati $skipped."

    /** "Langkah 3 dari 8". Sebelum langkah pertama dimulai: "Langkah 0 dari 8". */
    val headline: String get() = "Langkah $current dari $total"

    /** "✅ 2 · ❌ 1 · ⏭ 0" untuk strip ringkas. */
    val tally: String get() = "✅ $done berhasil · ❌ $failed gagal · ⏭ $skipped dilewati"

    fun stateOf(n: Int): StepState? = steps.firstOrNull { it.n == n }?.state

    /**
     * Ringkasan hasil sebagai teks polos untuk disalin/dibagikan. Status ditulis dengan kata
     * (Berhasil/Gagal/Dilewati) dan tingkat akses dengan namanya, bukan hanya emoji, supaya terbaca
     * di aplikasi mana pun. Kosong bila belum ada langkah.
     */
    fun asText(): String {
        if (steps.isEmpty()) return ""
        val sb = StringBuilder("Ringkasan tugas AICC\n")
        sb.append("Berhasil: ${changedSteps.size + plainDone} · Gagal: $failed · Dilewati: $skipped\n")
        for (st in steps) {
            val status = if (st.state == StepState.RUNNING) "Belum selesai" else st.state.word
            val tier = st.tierName
            sb.append("\n${st.n}. ${st.title}\n   $status")
            if (tier.isNotEmpty()) sb.append(" · $tier")
            if (st.undone) sb.append(" · Diurungkan")
            else if (st.undo.isNotEmpty()) sb.append(" · Bisa diurungkan")
            if (st.detail.isNotBlank()) sb.append("\n   ").append(st.detail)
        }
        return sb.toString().trimEnd()
    }

    // Ringkasan hasil (Poin 3): apa yang diubah, dilewati, gagal.
    /** Langkah yang mengubah sesuatu (🟡/🔴) dan selesai. */
    val changedSteps: List<RunStep> get() = steps.filter { it.changed }
    /** Langkah selesai yang tidak mengubah apa pun (baca saja, ketuk biasa, pesan akhir). */
    val plainDone: Int get() = steps.count { it.state == StepState.DONE && !it.changed }
    val skippedSteps: List<RunStep> get() = steps.filter { it.state == StepState.SKIPPED }
    val failedSteps: List<RunStep> get() = steps.filter { it.state == StepState.FAILED }
    val undoable: List<RunStep> get() = steps.filter { it.canUndo }
}

/**
 * Catatan satu proses agen: stepper (per langkah) dan log langsung (per aksi). Murni, tanpa tampilan,
 * supaya mudah diuji. Aman dipanggil dari thread mana pun; [onChange] dipanggil di thread pemanggil,
 * jadi penerima yang menyentuh tampilan harus memindahkannya ke thread utama.
 */
class AgentRun(initialTotal: Int, private val clock: () -> Long = { System.currentTimeMillis() }) {
    /** Batas langkah. Naik sekali bila tugas masih maju ([extendTotal]); dibaca tampilan lewat [snapshot]. */
    @Volatile var total: Int = initialTotal
        private set

    private class MStep(val n: Int) {
        var title = "Membaca layar…"
        var tierDot = ""
        var state = StepState.RUNNING
        var note = ""
        var detail = ""
        var undo: List<String> = emptyList()
        var undone = false
        var line: MLine? = null
    }

    private class MLine(val time: String, val n: Int, var icon: String, var text: String)

    private val lock = Any()
    private val steps = ArrayList<MStep>()
    private val lines = ArrayList<MLine>()
    private var current = 0

    @Volatile var onChange: (() -> Unit)? = null

    private fun stamp(): String =
        SimpleDateFormat("HH:mm:ss", Locale.US).format(Date(clock()))

    private fun changed() {
        try { onChange?.invoke() } catch (_: Exception) {}
    }

    private fun find(n: Int): MStep? = steps.lastOrNull { it.n == n }

    /** Batas langkah diperpanjang menjadi [newTotal] (diabaikan bila tidak lebih besar). */
    fun extendTotal(newTotal: Int) {
        synchronized(lock) {
            if (newTotal <= total) return
            total = newTotal
        }
        changed()
    }

    /** Langkah [n] dimulai: tampil ⏳ sementara AI memilih aksi. */
    fun begin(n: Int) {
        synchronized(lock) {
            if (find(n) != null) return
            val s = MStep(n)
            steps.add(s)
            current = n
            val l = MLine(stamp(), n, StepState.RUNNING.icon, s.title)
            s.line = l
            lines.add(l)
            trim()
        }
        changed()
    }

    /** Aksi langkah [n] sudah diketahui: judul, dan titik tingkat akses (🟢🟡🔴) bila ada. */
    fun describe(n: Int, title: String, tierDot: String = "") {
        synchronized(lock) {
            val s = find(n) ?: return
            s.title = title.trim()
            s.tierDot = tierDot
            refreshLine(s)
        }
        changed()
    }

    /** Catatan singkat di baris yang masih berjalan, mis. "menunggu izin". Kosong untuk menghapus. */
    fun note(n: Int, note: String) {
        synchronized(lock) {
            val s = find(n) ?: return
            if (s.state.finished) return
            s.note = note
            refreshLine(s)
        }
        changed()
    }

    /** Langkah [n] selesai dengan [state]; [detail] adalah hasil singkatnya. */
    fun finish(n: Int, state: StepState, detail: String = "") {
        synchronized(lock) {
            val s = find(n) ?: return
            s.state = state
            s.note = ""
            s.detail = detail.replace('\n', ' ').trim().take(140)
            refreshLine(s)
        }
        changed()
    }

    /** Langkah [n] membuat cadangan di tong WRT: [names] dipakai tombol Urungkan. */
    fun setUndo(n: Int, names: List<String>) {
        synchronized(lock) {
            val s = find(n) ?: return
            s.undo = names.toList()
            refreshLine(s)
        }
        changed()
    }

    /** Langkah [n] sudah diurungkan; [detail] hasil singkatnya. */
    fun markUndone(n: Int, detail: String = "") {
        synchronized(lock) {
            val s = find(n) ?: return
            s.undone = true
            if (detail.isNotBlank()) s.detail = detail.replace('\n', ' ').trim().take(140)
            refreshLine(s)
        }
        changed()
    }

    /** Baris bebas yang bukan aksi (mis. "Agen mulai", "Dihentikan"). */
    fun say(text: String, icon: String = "") {
        synchronized(lock) {
            lines.add(MLine(stamp(), 0, icon, text.replace('\n', ' ').trim().take(200)))
            trim()
        }
        changed()
    }

    /**
     * Proses berhenti: langkah yang masih ⏳ ditutup sebagai [state] (biasanya ⏭ saat dihentikan
     * atau dilewati, ❌ saat galat) supaya stepper tidak menggantung.
     */
    fun closeOpen(state: StepState, why: String = "") {
        var any = false
        synchronized(lock) {
            for (s in steps) if (!s.state.finished) {
                s.state = state
                s.note = ""
                if (why.isNotBlank()) s.detail = why.take(140)
                refreshLine(s)
                any = true
            }
        }
        if (any) changed()
    }

    fun snapshot(): RunSnapshot = synchronized(lock) {
        RunSnapshot(
            total,
            current,
            steps.map { RunStep(it.n, it.title, it.tierDot, it.state, it.note, it.detail, it.undo, it.undone) },
            lines.map { RunLine(it.time, it.n, it.icon, it.text) },
        )
    }

    private fun refreshLine(s: MStep) {
        val l = s.line ?: return
        l.icon = s.state.icon
        val head = if (s.tierDot.isNotEmpty()) s.tierDot + " " + s.title else s.title
        l.text = buildString {
            append(head)
            if (s.note.isNotEmpty()) append(" · ").append(s.note)
            if (s.detail.isNotEmpty()) append(" → ").append(s.detail)
            if (s.undone) append(" · ↩ diurungkan")
            else if (s.undo.isNotEmpty()) append(" · ↩ bisa diurungkan")
        }
    }

    private fun trim() {
        // Batasi memori: 400 baris terakhir cukup untuk tugas terpanjang (60 langkah).
        if (lines.size > 400) lines.subList(0, lines.size - 300).clear()
    }

    companion object {
        /**
         * Menilai teks hasil aksi: ❌ bila gagal atau ditolak, ✅ bila berhasil. Hasil dari layanan
         * aksesibilitas berupa kalimat Indonesia pendek ("Gagal mengisi [3].", "Ditolak: ...").
         */
        fun classify(result: String, screenUnchanged: Boolean = false): StepState {
            val r = result.trim()
            if (r.startsWith("Sudah di ujung")) return StepState.DONE
            if (screenUnchanged) return StepState.FAILED
            return if (FAIL.containsMatchIn(r)) StepState.FAILED else StepState.DONE
        }

        private val FAIL = Regex(
            "^(gagal|ditolak|tidak bisa|tidak ada|aksi tidak dikenal|nama aplikasi kosong|elemen \\[|kelompok \\[)" +
                "|\\bgagal\\b|tidak ditemukan|sudah tidak ada|bukan kolom|tidak didukung|tidak bisa|tidak ada di daftar",
            RegexOption.IGNORE_CASE
        )
    }
}
