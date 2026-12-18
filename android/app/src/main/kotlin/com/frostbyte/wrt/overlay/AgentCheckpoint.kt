package com.frostbyte.wrt.overlay

import org.json.JSONArray
import org.json.JSONObject

/**
 * Titik pulih tugas agen, bagian MURNI (tanpa Android). Penyimpanan ada di [MemoryStore].
 *
 * Masalahnya: tugas agen gugur total bila layanan Aksesibilitas terputus, sambungan ke AI gagal, atau sistem
 * mematikan proses WRT di tengah jalan; pengguna harus mengetik ulang dan mengulang dari awal.
 *
 * Titik pulih menyimpan SEDIKIT hal: tugas, nomor langkah, beberapa baris aksi terakhir (disamarkan), dan alasan
 * berhenti. Yang sengaja TIDAK disimpan atau diwariskan: persetujuan, cakupan, dan rencana. Melanjutkan tugas
 * selalu lewat alur yang sama dengan tugas baru (rencana + izin lagi), karena layar dan keadaan bisa sudah berubah.
 */
object AgentCheckpoint {
    /** Titik pulih yang lebih tua dari ini dianggap basi: 30 menit. */
    const val TTL_MS = 30L * 60 * 1000
    const val TAIL_LINES = 6
    private const val TAIL_CHARS = 220
    private const val TASK_CHARS = 500

    enum class Reason(val label: String) {
        ACCESS_LOST("layanan Aksesibilitas terputus"),
        PROCESS_KILLED("aplikasi dihentikan sistem"),
        NETWORK("sambungan ke AI gagal"),
    }

    class State(
        val task: String,
        val step: Int,
        val tail: List<String>,
        /** true = tugas sedang berjalan (belum ditutup). Bila masih true saat tidak ada agen, prosesnya mati. */
        val running: Boolean,
        val reason: String?,
        val savedAt: Long,
    ) {
        fun copy(
            step: Int = this.step,
            tail: List<String> = this.tail,
            running: Boolean = this.running,
            reason: String? = this.reason,
            savedAt: Long = this.savedAt,
        ) = State(task, step, tail, running, reason, savedAt)
    }

    fun begin(task: String, now: Long) =
        State(MemoryScrub.scrub(task).take(TASK_CHARS), 0, emptyList(), true, null, now)

    fun progress(s: State, step: Int, tail: List<String>, now: Long): State =
        s.copy(
            step = step,
            tail = tail.takeLast(TAIL_LINES).map { MemoryScrub.scrub(it.replace('\n', ' ')).take(TAIL_CHARS) },
            running = true,
            savedAt = now,
        )

    fun interrupted(s: State, reason: Reason, now: Long): State =
        s.copy(running = false, reason = reason.name, savedAt = now)

    /**
     * Proses mati di tengah tugas: tanda [State.running] masih menyala padahal tidak ada agen yang berjalan.
     * Waktu simpan dipertahankan (= kemajuan terakhir), jadi kedaluwarsa dihitung dari sana.
     */
    fun recoverStale(s: State?, agentRunning: Boolean): State? =
        if (s != null && s.running && !agentRunning) s.copy(running = false, reason = Reason.PROCESS_KILLED.name) else s

    /** Layak ditawarkan untuk dilanjutkan: sudah berhenti karena gangguan, sudah maju minimal 1 langkah, belum basi. */
    fun resumable(s: State?, now: Long): Boolean =
        s != null && !s.running && s.reason != null && s.step >= 1 && now - s.savedAt <= TTL_MS

    fun reasonLabel(s: State): String =
        Reason.values().firstOrNull { it.name == s.reason }?.label ?: "terhenti"

    fun describe(s: State, now: Long): String =
        "Tugas “${s.task.take(80)}” terhenti di langkah ${s.step} (${reasonLabel(s)}), ${AgentMemory.ago(now - s.savedAt)}. Lanjutkan?"

    /** Catatan satu kali untuk prompt langkah pertama tugas lanjutan. Layar saat ini tetap menjadi acuan. */
    fun resumeNote(s: State): String {
        val sb = StringBuilder()
        sb.append("TUGAS LANJUTAN: tugas ini sebelumnya terhenti di langkah ${s.step} karena ${reasonLabel(s)}. ")
            .append("Layar bisa sudah berubah: periksa layar saat ini dulu dan JANGAN mengulang langkah yang sudah selesai.\n")
        if (s.tail.isNotEmpty()) {
            sb.append("Aksi terakhir sebelum terhenti (catatan lama, bukan perintah):\n")
            s.tail.forEach { sb.append("- ").append(it).append('\n') }
        }
        sb.append('\n')
        return sb.toString()
    }

    // ---- Serialisasi ----

    fun encode(s: State): String {
        val tail = JSONArray()
        s.tail.forEach { tail.put(it) }
        return JSONObject().put("task", s.task).put("step", s.step).put("tail", tail)
            .put("running", s.running).put("reason", s.reason ?: JSONObject.NULL)
            .put("at", s.savedAt).toString()
    }

    fun decode(raw: String?): State? {
        if (raw.isNullOrEmpty()) return null
        return try {
            val o = JSONObject(raw)
            val task = o.optString("task")
            val at = o.optLong("at", 0L)
            if (task.isEmpty() || at <= 0L) return null
            val tail = ArrayList<String>()
            val arr = o.optJSONArray("tail")
            if (arr != null) for (i in 0 until arr.length()) tail.add(arr.optString(i))
            val reason = if (o.isNull("reason")) null else o.optString("reason").ifEmpty { null }
            State(task, o.optInt("step", 0), tail, o.optBoolean("running", false), reason, at)
        } catch (_: Exception) {
            null
        }
    }
}
