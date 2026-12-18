package com.frostbyte.wrt.overlay

import android.content.Context

/**
 * Penyimpanan ingatan di perangkat. Semua isi dienkripsi AES-GCM dengan kunci Android Keystore yang sama
 * dengan kunci API ([AiPrefs.seal]). Bila Keystore tidak tersedia, TIDAK ada yang disimpan (bukan teks polos).
 *
 * Isinya: obrolan Kopilot ([ChatMemory]), catatan antar tugas ([AgentMemory]), dan titik pulih tugas
 * ([AgentCheckpoint]). Semuanya berhenti dan terhapus bila [AiPrefs.memory] dimatikan atau pengguna menekan Lupakan.
 */
object MemoryStore {
    private const val PREF = "wrt_ai_memory"
    private const val K_CHAT = "chat"
    private const val K_CHAT_AICC = "chat_aicc"
    private const val K_NOTES = "notes"
    private const val K_CHECKPOINT = "checkpoint"

    private fun p(ctx: Context) = ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE)

    private fun read(ctx: Context, key: String): String? {
        val enc = p(ctx).getString(key, null) ?: return null
        return AiPrefs.unseal(enc)
    }

    private fun write(ctx: Context, key: String, plain: String) {
        val enc = AiPrefs.seal(plain) ?: return
        p(ctx).edit().putString(key, enc).apply()
    }

    private fun drop(ctx: Context, key: String) {
        p(ctx).edit().remove(key).apply()
    }

    /** Hapus semua ingatan sekaligus. */
    @Synchronized
    fun wipe(ctx: Context) {
        p(ctx).edit().clear().apply()
    }

    // ---- Obrolan ----

    /** Obrolan Kopilot (Tanya) dan obrolan AICC (Kerjakan) disimpan terpisah, seperti panelnya. */
    private fun chatKey(aicc: Boolean) = if (aicc) K_CHAT_AICC else K_CHAT

    @Synchronized
    fun loadChat(ctx: Context, aicc: Boolean): List<Pair<String, String>> {
        if (!AiPrefs.memory(ctx)) return emptyList()
        return ChatMemory.decode(read(ctx, chatKey(aicc)), System.currentTimeMillis())
    }

    @Synchronized
    fun saveChat(ctx: Context, turns: List<Pair<String, String>>, aicc: Boolean) {
        if (!AiPrefs.memory(ctx)) return
        if (turns.isEmpty()) { drop(ctx, chatKey(aicc)); return }
        write(ctx, chatKey(aicc), ChatMemory.encode(turns, System.currentTimeMillis()))
    }

    @Synchronized
    fun clearChat(ctx: Context, aicc: Boolean) = drop(ctx, chatKey(aicc))

    // ---- Catatan antar tugas ----

    @Synchronized
    fun notes(ctx: Context): List<AgentMemory.Note> {
        if (!AiPrefs.memory(ctx)) return emptyList()
        return AgentMemory.prune(AgentMemory.decode(read(ctx, K_NOTES)), System.currentTimeMillis())
    }

    @Synchronized
    fun remember(ctx: Context, task: String, status: String, finalMsg: String, steps: Int) {
        if (!AiPrefs.memory(ctx)) return
        val now = System.currentTimeMillis()
        val note = AgentMemory.makeNote(task, status, finalMsg, steps, now) ?: return
        write(ctx, K_NOTES, AgentMemory.encode(AgentMemory.append(notes(ctx), note, now)))
    }

    // ---- Titik pulih ----

    @Synchronized
    fun checkpoint(ctx: Context): AgentCheckpoint.State? {
        if (!AiPrefs.memory(ctx)) return null
        return AgentCheckpoint.decode(read(ctx, K_CHECKPOINT))
    }

    @Synchronized
    fun saveCheckpoint(ctx: Context, s: AgentCheckpoint.State) {
        if (!AiPrefs.memory(ctx)) return
        write(ctx, K_CHECKPOINT, AgentCheckpoint.encode(s))
    }

    @Synchronized
    fun clearCheckpoint(ctx: Context) = drop(ctx, K_CHECKPOINT)

    /**
     * Titik pulih yang layak ditawarkan sekarang, atau null. Bila tanda "berjalan" masih menyala padahal
     * tidak ada agen, proses WRT dimatikan sistem di tengah tugas: ditandai dan disimpan sebagai gangguan.
     */
    @Synchronized
    fun pendingResume(ctx: Context): AgentCheckpoint.State? {
        val raw = checkpoint(ctx) ?: return null
        val fixed = AgentCheckpoint.recoverStale(raw, AgentControl.anyRunning())
        if (fixed !== raw && fixed != null) saveCheckpoint(ctx, fixed)
        val now = System.currentTimeMillis()
        return if (AgentCheckpoint.resumable(fixed, now)) fixed else null
    }

    // ---- Catatan lanjutan satu kali (bukan disimpan: hanya antar panel dan agen dalam proses yang sama) ----

    @Volatile private var staged: Pair<String, String>? = null
    @Volatile private var stagedAt = 0L
    private const val STAGE_TTL_MS = 10L * 60 * 1000

    /** Panel menyiapkan catatan lanjutan untuk [task] sebelum alur rencana dan izin berjalan seperti biasa. */
    fun stageResume(task: String, note: String) {
        staged = task to note
        stagedAt = System.currentTimeMillis()
    }

    /** Agen mengambil catatan itu sekali, hanya bila tugasnya sama dan belum basi. */
    fun takeResumeNote(task: String): String? {
        val s = staged ?: return null
        staged = null
        return if (s.first == task && System.currentTimeMillis() - stagedAt <= STAGE_TTL_MS) s.second else null
    }
}
