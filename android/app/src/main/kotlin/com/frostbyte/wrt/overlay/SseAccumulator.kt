package com.frostbyte.wrt.overlay

import org.json.JSONArray
import org.json.JSONObject

/**
 * Menyusun balasan streaming (SSE, format OpenAI) menjadi satu objek `message` seperti balasan biasa,
 * supaya [AgentReply.extract] bekerja sama untuk kedua jalur. Murni (tanpa Android), bisa diuji di JVM.
 *
 * Potongan tool-call datang bertahap: nama sekali, argumen bertahap. Dikelompokkan menurut `index`;
 * provider yang tidak memberi `index` (sebagian) diperlakukan berurutan menurut `id` baru.
 */
class SseAccumulator {
    private val content = StringBuilder()
    private class Call { var name = ""; val args = StringBuilder() }
    private val calls = ArrayList<Call>()
    private var lastCall = -1
    var finishReason: String = ""
        private set
    var error: String? = null
        private set

    /** Satu baris SSE ("data: {...}"). Baris lain, [DONE], dan JSON rusak diabaikan. */
    fun feed(line: String) {
        if (!line.startsWith("data:")) return
        val d = line.removePrefix("data:").trim()
        if (d.isEmpty() || d == "[DONE]") return
        val j = try { JSONObject(d) } catch (_: Exception) { return }
        j.optJSONObject("error")?.let { error = it.optString("message", it.toString()).take(160) }
        val choice = j.optJSONArray("choices")?.optJSONObject(0) ?: return
        choice.optString("finish_reason").takeIf { it.isNotEmpty() && it != "null" }?.let { finishReason = it }
        val delta = choice.optJSONObject("delta") ?: return
        val c = delta.opt("content")
        if (c is String) content.append(c)
        val tcs = delta.optJSONArray("tool_calls") ?: return
        for (i in 0 until tcs.length()) {
            val tc = tcs.optJSONObject(i) ?: continue
            val idx = if (tc.has("index")) tc.optInt("index", 0)
            else if (tc.optString("id").isNotEmpty() || lastCall < 0) calls.size
            else lastCall
            while (calls.size <= idx) calls.add(Call())
            lastCall = idx
            val fn = tc.optJSONObject("function") ?: continue
            fn.optString("name").takeIf { it.isNotEmpty() }?.let { calls[idx].name = it }
            val a = fn.opt("arguments")
            if (a is String) calls[idx].args.append(a)
        }
    }

    /** Teks isi yang terkumpul sejauh ini (untuk tampilan bertahap). */
    fun text(): String = content.toString()

    fun message(): JSONObject {
        val m = JSONObject().put("content", content.toString())
        val used = calls.filter { it.name.isNotEmpty() || it.args.isNotEmpty() }
        if (used.isNotEmpty()) {
            val arr = JSONArray()
            for (c in used) {
                arr.put(JSONObject().put("type", "function").put(
                    "function", JSONObject().put("name", c.name).put("arguments", c.args.toString())
                ))
            }
            m.put("tool_calls", arr)
        }
        return m
    }
}
