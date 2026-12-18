package com.frostbyte.wrt.overlay

import org.json.JSONArray
import org.json.JSONObject

/**
 * Skema dan pengurai balasan model untuk Mode Agen. Semua logika di sini murni (tanpa Android),
 * jadi bisa diuji di JVM.
 *
 * Urutan upaya (dipilih [AiAgent] sesuai kemampuan provider, turun otomatis bila ditolak):
 *  1. Tool-calling: fungsi "act" dengan skema [toolSpec]; argumennya sudah JSON valid.
 *  2. JSON mode (`response_format`): isi pesan dijamin berupa satu objek JSON.
 *  3. Teks bebas: [parse] mengambil objek JSON dari teks (tahan <think>, pagar kode, teks di sekitar).
 *
 * Apa pun jalurnya, hasilnya melewati [parse] + [validate], jadi nama aksi yang keliru, angka yang
 * ditulis sebagai teks ("[3]"), dan kolom wajib yang hilang ditangani di satu tempat.
 */
object AgentReply {
    const val TOOL_NAME = "act"

    /** Semua aksi yang dikenal agen. Harus sama dengan cabang `when` di [AiAgent]. */
    val ACTIONS: List<String> = listOf(
        "tap", "long_press", "type", "submit",
        "tap_xy", "look",
        "scroll_down", "scroll_up", "swipe_left", "swipe_right",
        "back", "home", "notifications", "quick_settings", "recents",
        "open_app", "open_url", "wait", "device_status", "list_apps",
        "open_settings", "app_info",
        "scan_cleanup", "trash_group", "restore_trash", "scan_photos", "delete_photos", "install_apk",
        "shell", "ask", "done",
    )

    /** Nama aksi yang sering salah ditulis model -> nama resmi. */
    val ALIASES: Map<String, String> = mapOf(
        "click" to "tap", "press" to "tap", "klik" to "tap", "ketuk" to "tap",
        "input" to "type", "fill" to "type", "write" to "type", "isi" to "type",
        "enter" to "submit", "search" to "submit",
        "swipe_up" to "scroll_down", "swipe_down" to "scroll_up",
        "longpress" to "long_press", "long_click" to "long_press",
        "finish" to "done", "complete" to "done", "selesai" to "done",
        "kembali" to "back", "goto" to "open_url", "navigate" to "open_url",
        "sh" to "shell", "bash" to "shell",
        "tap_xy" to "tap_xy", "tap_point" to "tap_xy", "click_xy" to "tap_xy", "tap_coordinates" to "tap_xy",
        "screenshot" to "look", "see" to "look", "view" to "look",
    )

    private val ID_ACTIONS = setOf("tap", "long_press", "type", "submit", "trash_group", "restore_trash", "delete_photos")

    /** Definisi tool tunggal "act" (format OpenAI-compatible `tools`). */
    fun toolSpec(visionAvailable: Boolean): JSONArray {
        val actions = if (visionAvailable) ACTIONS else ACTIONS.filter { it != "tap_xy" && it != "look" }
        val props = JSONObject()
            .put("action", JSONObject().put("type", "string").put("enum", JSONArray(actions)))
            .put("id", JSONObject().put("type", "integer").put("description", "Nomor elemen [n] dari daftar layar"))
            .put("text", JSONObject().put("type", "string").put("description", "Isi untuk type / nama berkas / perintah shell"))
            .put("submit", JSONObject().put("type", "boolean").put("description", "type: tekan Enter/cari sesudah mengisi"))
            .put("app", JSONObject().put("type", "string"))
            .put("page", JSONObject().put("type", "string"))
            .put("url", JSONObject().put("type", "string"))
            .put("query", JSONObject().put("type", "string"))
            .put("seconds", JSONObject().put("type", "integer"))
            .put("message", JSONObject().put("type", "string").put("description", "Untuk ask / done"))
            .put("reason", JSONObject().put("type", "string").put("description", "Alasan singkat"))
        if (visionAvailable) {
            props.put("x", JSONObject().put("type", "integer").put("minimum", 0).put("maximum", 1000)
                .put("description", "tap_xy: kiri(0)..kanan(1000) pada tangkapan layar"))
            props.put("y", JSONObject().put("type", "integer").put("minimum", 0).put("maximum", 1000)
                .put("description", "tap_xy: atas(0)..bawah(1000) pada tangkapan layar"))
        }
        val fn = JSONObject()
            .put("name", TOOL_NAME)
            .put("description", "Pilih TEPAT SATU aksi berikutnya untuk mengoperasikan layar.")
            .put("parameters", JSONObject()
                .put("type", "object")
                .put("properties", props)
                .put("required", JSONArray(listOf("action"))))
        return JSONArray().put(JSONObject().put("type", "function").put("function", fn))
    }

    /** `tool_choice` yang memaksa pemanggilan "act". */
    fun toolChoice(): JSONObject =
        JSONObject().put("type", "function").put("function", JSONObject().put("name", TOOL_NAME))

    /**
     * Ambil teks aksi dari objek `message` balasan: argumen tool-call bila ada, kalau tidak isi pesan.
     * Argumen tool yang kosong/rusak jatuh kembali ke isi pesan.
     */
    fun extract(message: JSONObject): String {
        val calls = message.optJSONArray("tool_calls")
        if (calls != null) {
            for (i in 0 until calls.length()) {
                val fn = calls.optJSONObject(i)?.optJSONObject("function") ?: continue
                val name = fn.optString("name")
                if (name.isNotEmpty() && name != TOOL_NAME) {
                    // Sebagian model menaruh nama aksi sebagai nama fungsi: {"name":"tap","arguments":"{\"id\":3}"}.
                    val args = fn.opt("arguments")
                    val o = when (args) {
                        is JSONObject -> args
                        is String -> try { JSONObject(args) } catch (_: Exception) { JSONObject() }
                        else -> JSONObject()
                    }
                    if (!o.has("action")) o.put("action", name)
                    return o.toString()
                }
                val args = fn.opt("arguments")
                val s = when (args) {
                    is JSONObject -> args.toString()
                    is String -> args
                    else -> ""
                }
                if (s.isNotBlank()) return s
            }
        }
        val c = message.opt("content")
        return when (c) {
            is String -> c
            is JSONArray -> buildString {
                for (i in 0 until c.length()) c.optJSONObject(i)?.optString("text")?.let { append(it) }
            }
            else -> ""
        }
    }

    /** Semua objek JSON seimbang di [raw] (peka tanda kutip), berurutan. */
    fun jsonObjects(raw: String): List<String> {
        val out = ArrayList<String>()
        var depth = 0
        var start = -1
        var inStr = false
        var esc = false
        for (i in raw.indices) {
            val ch = raw[i]
            if (inStr) {
                if (esc) esc = false else if (ch == '\\') esc = true else if (ch == '"') inStr = false
                continue
            }
            when (ch) {
                '"' -> if (depth > 0) inStr = true
                '{' -> { if (depth == 0) start = i; depth++ }
                '}' -> if (depth > 0) {
                    depth--
                    if (depth == 0 && start >= 0) { out.add(raw.substring(start, i + 1)); start = -1 }
                }
            }
        }
        return out
    }

    /** Hasil penguraian: [action] siap pakai, atau [error] berisi alasan yang bisa dibacakan ke model. */
    class Parsed(val action: JSONObject?, val error: String?)

    /**
     * Ambil aksi dari jawaban model. Tahan terhadap: blok <think>, pagar kode, teks di sekitar JSON,
     * dan lebih dari satu objek (dipakai objek terakhir yang punya "action"). Nama aksi dinormalkan,
     * angka bertipe teks diperbaiki, lalu kolom wajib diperiksa.
     */
    fun parse(raw: String): Parsed {
        val clean = raw.replace(Regex("(?is)<think>.*?</think>"), " ")
        var lastError: String? = null
        for (cand in jsonObjects(clean).asReversed()) {
            val o = try { JSONObject(cand) } catch (_: Exception) { continue }
            val a = o.opt("action")?.toString()?.trim()?.lowercase().orEmpty()
            if (a.isEmpty()) continue
            o.put("action", ALIASES[a] ?: a)
            coerce(o)
            val err = validate(o)
            if (err == null) return Parsed(o, null)
            lastError = err
        }
        return Parsed(null, lastError ?: "balasan bukan satu objek JSON dengan kolom \"action\"")
    }

    private fun intOf(v: Any?): Int? = when (v) {
        is Number -> v.toInt()
        is String -> Regex("-?\\d+").find(v)?.value?.toIntOrNull()
        else -> null
    }

    /** Perbaiki tipe yang sering meleset: "3", "[3]", 3.0, "true". */
    fun coerce(o: JSONObject) {
        for (k in listOf("id", "x", "y", "seconds")) {
            if (!o.has(k)) continue
            val n = intOf(o.opt(k))
            if (n != null) o.put(k, n) else o.remove(k)
        }
        if (o.has("submit")) {
            val v = o.opt("submit")
            if (v is String) o.put("submit", v.trim().equals("true", ignoreCase = true))
        }
        for (k in listOf("text", "app", "page", "url", "query", "message", "reason")) {
            val v = o.opt(k)
            if (v != null && v != JSONObject.NULL && v !is String) o.put(k, v.toString())
            if (v == JSONObject.NULL) o.remove(k)
        }
    }

    /** Pesan galat (bahasa Indonesia, untuk model) atau null bila aksinya lengkap. */
    fun validate(o: JSONObject): String? {
        val a = o.optString("action")
        if (a !in ACTIONS) return "aksi \"$a\" tidak dikenal"
        fun blank(k: String) = o.optString(k).isBlank()
        return when {
            a in ID_ACTIONS && o.optInt("id", -1) < 0 -> "aksi $a butuh \"id\" berupa angka dari daftar layar"
            a == "type" && !o.has("text") -> "aksi type butuh \"text\""
            a == "tap_xy" && (o.optInt("x", -1) !in 0..1000 || o.optInt("y", -1) !in 0..1000) ->
                "aksi tap_xy butuh \"x\" dan \"y\" (0..1000)"
            (a == "open_app" || a == "app_info") && blank("app") -> "aksi $a butuh \"app\""
            a == "open_url" && blank("url") -> "aksi open_url butuh \"url\""
            a == "open_settings" && blank("page") -> "aksi open_settings butuh \"page\""
            (a == "shell" || a == "install_apk") && blank("text") -> "aksi $a butuh \"text\""
            else -> null
        }
    }
}
