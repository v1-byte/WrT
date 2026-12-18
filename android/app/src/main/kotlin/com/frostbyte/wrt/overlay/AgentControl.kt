package com.frostbyte.wrt.overlay

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.util.Collections

/** Semua agen Droid yang sedang berjalan. Dipakai tombol darurat "Hentikan semua". */
object AgentControl {
    private val active: MutableSet<AiAgent> = Collections.synchronizedSet(LinkedHashSet<AiAgent>())

    fun register(a: AiAgent, ctx: Context? = null) {
        active.add(a)
        if (ctx != null) StopFab.show(ctx)
    }

    fun unregister(a: AiAgent) {
        active.remove(a)
        if (!anyRunning()) StopFab.hide()
    }

    fun anyRunning(): Boolean = synchronized(active) { active.isNotEmpty() }

    /** Minta SEMUA agen berhenti (termasuk yang menunggu persetujuan). Mengembalikan jumlahnya. */
    fun stopAll(): Int {
        val list = synchronized(active) { active.toList() }
        list.forEach { it.stop() }
        return list.size
    }
}

/**
 * Riwayat tugas Mode Kerjakan (disimpan di perangkat, tanpa kunci API). Maks [MAX_ITEMS]
 * tugas terakhir; log tiap tugas dipotong ke [MAX_LOG] karakter.
 */
object AgentHistory {
    private const val PREF = "wrt_ai_history"
    private const val KEY = "items"
    private const val MAX_ITEMS = 30
    private const val MAX_LOG = 4000

    @Synchronized
    fun add(ctx: Context, task: String, startMs: Long, endMs: Long, status: String, steps: Int, log: String) {
        val prefs = ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE)
        val arr = read(prefs.getString(KEY, null))
        arr.put(
            JSONObject()
                .put("task", task.take(200))
                .put("start", startMs)
                .put("end", endMs)
                .put("status", status)
                .put("steps", steps)
                .put("log", log.take(MAX_LOG))
        )
        val out = JSONArray()
        for (i in maxOf(0, arr.length() - MAX_ITEMS) until arr.length()) out.put(arr.get(i))
        prefs.edit().putString(KEY, out.toString()).apply()
    }

    /** Riwayat terbaru dulu. */
    @Synchronized
    fun list(ctx: Context): List<JSONObject> {
        val arr = read(ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE).getString(KEY, null))
        return (arr.length() - 1 downTo 0).mapNotNull { arr.optJSONObject(it) }
    }

    private fun read(raw: String?): JSONArray = try {
        JSONArray(raw ?: "[]")
    } catch (_: Exception) {
        JSONArray()
    }
}
