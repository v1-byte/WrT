package com.frostbyte.wrt.overlay

import org.json.JSONObject

/**
 * Memilih model pengganti dari daftar `GET /models` milik provider ketika model yang dipatok mati (404).
 * Tidak ada daftar ID mati yang ditulis tangan: pemilihan berdasarkan KELUARGA nama (mis. "gemini" + "flash")
 * lalu versi tertinggi yang stabil. Bagian murni (tanpa jaringan) ada di companion agar bisa diuji di JVM.
 */
object ModelResolver {
    /** Model bukan-chat yang tidak boleh dipilih. */
    private val NOT_CHAT = Regex(
        "embed|whisper|tts|audio|speech|guard|moderat|safeguard|rerank|transcri|realtime|imagen|dall|image|veo|" +
            "video|vision-only|ocr|aqa|bison|gecko|clip|diffusion|sdxl|flux|stable",
        RegexOption.IGNORE_CASE
    )
    private val UNSTABLE = Regex("preview|exp|beta|alpha|dev|\\d{4}-\\d{2}-\\d{2}|-\\d{8}|-\\d{4}$|-\\d{3,4}$", RegexOption.IGNORE_CASE)
    private val DATE = Regex("\\d{4}-\\d{2}-\\d{2}|-\\d{8}|-\\d{4}$")

    /** Token nama tanpa angka, sepanjang >= 3 huruf: keluarga model. "gemini-3.8-flash" -> [gemini, flash]. */
    fun family(model: String): List<String> =
        model.substringAfterLast('/').split(Regex("[-_.:]"))
            .map { it.lowercase() }
            .filter { it.length >= 3 && it.none { c -> c.isDigit() } && it != "latest" && it != "preview" }

    /** Vektor versi dari semua angka di nama (tanggal dibuang) untuk membandingkan "lebih baru". */
    fun version(model: String): List<Int> =
        Regex("\\d+").findAll(model.replace(DATE, "")).mapNotNull { it.value.take(6).toIntOrNull() }.toList()

    private fun cmp(a: List<Int>, b: List<Int>): Int {
        for (i in 0 until maxOf(a.size, b.size)) {
            val x = a.getOrElse(i) { -1 }
            val y = b.getOrElse(i) { -1 }
            if (x != y) return x.compareTo(y)
        }
        return 0
    }

    /** Samakan bentuk ID: Gemini mengembalikan "models/gemini-...". */
    fun normalize(id: String): String = id.removePrefix("models/")

    /**
     * Pilih model dari [available] untuk menggantikan [wanted], atau null bila tidak ada kandidat chat.
     * 1) [wanted] sendiri bila masih ada; 2) satu keluarga, stabil dulu, versi tertinggi;
     * 3) keluarga cepat/murah (flash, mini, instant, small, lite); 4) kandidat chat mana pun.
     */
    fun pick(wanted: String, available: List<String>): String? {
        val ids = available.map { normalize(it) }.distinct()
        if (wanted.isNotBlank() && normalize(wanted) in ids) return normalize(wanted)
        val chat = ids.filter { !NOT_CHAT.containsMatchIn(it) }
        if (chat.isEmpty()) return null
        fun best(c: List<String>): String? =
            c.sortedWith(Comparator { a, b ->
                val sa = if (UNSTABLE.containsMatchIn(a)) 0 else 1
                val sb = if (UNSTABLE.containsMatchIn(b)) 0 else 1
                if (sa != sb) sa.compareTo(sb) else cmp(version(a), version(b))
            }).lastOrNull()
        val fam = family(wanted)
        if (fam.isNotEmpty()) {
            best(chat.filter { id -> fam.all { id.lowercase().contains(it) } })?.let { return it }
        }
        for (kw in listOf("flash", "mini", "instant", "small", "lite")) {
            best(chat.filter { it.lowercase().contains(kw) })?.let { return it }
        }
        return best(chat)
    }

    /** Ambil `data[].id` dari balasan `/models` (bentuk OpenAI); kosong bila tidak terbaca. */
    fun parseList(body: String): List<String> = try {
        val arr = JSONObject(body).optJSONArray("data")
        val out = ArrayList<String>()
        if (arr != null) for (i in 0 until arr.length()) {
            arr.optJSONObject(i)?.optString("id")?.takeIf { it.isNotBlank() }?.let { out.add(it) }
        }
        out
    } catch (_: Exception) {
        emptyList()
    }

    /** `.../chat/completions` -> `.../models` (kedua bentuk URL provider). */
    fun listUrl(chatUrl: String): String =
        chatUrl.substringBefore('?').removeSuffix("/").removeSuffix("/chat/completions") + "/models"
}
