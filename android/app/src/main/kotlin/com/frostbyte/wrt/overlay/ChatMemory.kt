package com.frostbyte.wrt.overlay

import org.json.JSONArray
import org.json.JSONObject

/**
 * Ingatan obrolan Kopilot yang MURNI (tanpa Android): apa yang disimpan, kapan kedaluwarsa, dan bagian
 * mana yang dikirim ke model. Penyimpanan ke perangkat ada di [MemoryStore].
 *
 * Sebelumnya riwayat hanya di memori dan selalu 12 pesan terakhir, jadi hilang saat aplikasi ditutup dan
 * satu jawaban panjang bisa menghabiskan jendela. Sekarang:
 *  - jendela prompt dibatasi ANGGARAN KARAKTER, bukan jumlah pesan;
 *  - giliran yang tidak muat diringkas menjadi satu baris daftar pertanyaan (tanpa panggilan model tambahan);
 *  - percakapan yang tidak aktif lebih dari [TTL_MS] dilupakan seluruhnya;
 *  - teks disamarkan lewat [MemoryScrub] sebelum disimpan.
 *
 * Giliran dipakai sebagai pasangan (peran, teks), peran "user" atau "assistant".
 */
object ChatMemory {
    /** Giliran yang disimpan di perangkat. */
    const val MAX_TURNS = 60

    /** Panjang satu giliran yang disimpan. */
    const val MAX_TURN_CHARS = 4000

    /** Percakapan yang tidak disentuh selama ini dilupakan: 14 hari. */
    const val TTL_MS = 14L * 24 * 60 * 60 * 1000

    /** Anggaran karakter riwayat yang dikirim ke model (kira-kira 3.000 token). */
    const val PROMPT_BUDGET = 12_000

    /** Ringkasan giliran lama: batas panjang dan jumlah pertanyaan. */
    const val DIGEST_MAX = 600
    const val DIGEST_QUESTIONS = 6
    private const val DIGEST_QUESTION_CHARS = 80

    /** Hasil [window]: giliran terbaru yang dikirim apa adanya + ringkasan giliran yang lebih lama (atau null). */
    class Window(val recent: List<Pair<String, String>>, val digest: String?)

    /** Bersihkan sebelum disimpan: buang peran/teks kosong, samarkan, potong, batasi jumlah, mulai dari giliran pengguna. */
    fun clean(turns: List<Pair<String, String>>): List<Pair<String, String>> =
        turns
            .filter { (r, t) -> (r == "user" || r == "assistant") && t.isNotBlank() }
            .map { (r, t) -> r to MemoryScrub.scrub(t).take(MAX_TURN_CHARS) }
            .takeLast(MAX_TURNS)
            .dropWhile { it.first != "user" }

    /**
     * Pilih bagian riwayat untuk prompt: dari yang terbaru mundur selama muat di [budget]. Giliran terakhir
     * selalu ikut (dipotong bila terlalu panjang). Hasil selalu dimulai dari giliran pengguna.
     */
    fun window(turns: List<Pair<String, String>>, budget: Int = PROMPT_BUDGET): Window {
        if (turns.isEmpty()) return Window(emptyList(), null)
        var used = 0
        var cut = turns.size // indeks pertama yang ikut
        for (i in turns.indices.reversed()) {
            val len = turns[i].second.length
            if (cut < turns.size && used + len > budget) break
            used += len
            cut = i
        }
        var recent = turns.subList(cut, turns.size).toMutableList()
        // Satu giliran yang melebihi anggaran sendirian: potong supaya tidak melonjakkan prompt.
        if (recent.size == 1 && recent[0].second.length > budget) {
            recent[0] = recent[0].first to recent[0].second.takeLast(budget)
        }
        // Mulai dari giliran pengguna; yang terbuang karena itu masuk ke bagian "lama".
        var start = cut
        while (recent.isNotEmpty() && recent[0].first != "user") {
            recent = recent.drop(1).toMutableList()
            start++
        }
        return Window(recent, digest(turns.subList(0, start)))
    }

    /** Ringkasan lokal: beberapa pertanyaan pengguna terakhir dari giliran yang tidak muat. Null bila tidak ada. */
    fun digest(older: List<Pair<String, String>>): String? {
        val qs = older.filter { it.first == "user" }
            .takeLast(DIGEST_QUESTIONS)
            .map { it.second.replace(Regex("\\s+"), " ").trim().take(DIGEST_QUESTION_CHARS) }
            .filter { it.isNotEmpty() }
        if (qs.isEmpty()) return null
        val head = "Sebelumnya dalam percakapan ini pengguna menanyakan (ringkasan, jawabannya tidak disertakan): "
        val body = qs.joinToString(" • ") { "“$it”" }
        return (head + body).take(DIGEST_MAX)
    }

    // ---- Serialisasi ----

    /** Format: {"v":1,"at":<ms terakhir diubah>,"turns":[{"r":"user","t":"..."}]}. */
    fun encode(turns: List<Pair<String, String>>, nowMs: Long): String {
        val arr = JSONArray()
        for ((r, t) in clean(turns)) arr.put(JSONObject().put("r", r).put("t", t))
        return JSONObject().put("v", 1).put("at", nowMs).put("turns", arr).toString()
    }

    /** Toleran: data rusak atau kedaluwarsa menjadi kosong, tidak melempar galat. */
    fun decode(raw: String?, nowMs: Long): List<Pair<String, String>> {
        if (raw.isNullOrEmpty()) return emptyList()
        return try {
            val o = JSONObject(raw)
            val at = o.optLong("at", 0L)
            if (at <= 0L || nowMs - at > TTL_MS) return emptyList()
            val arr = o.optJSONArray("turns") ?: return emptyList()
            val out = ArrayList<Pair<String, String>>()
            for (i in 0 until arr.length()) {
                val e = arr.optJSONObject(i) ?: continue
                val r = e.optString("r")
                val t = e.optString("t")
                if ((r == "user" || r == "assistant") && t.isNotBlank()) out.add(r to t.take(MAX_TURN_CHARS))
            }
            clean(out)
        } catch (_: Exception) {
            emptyList()
        }
    }
}
