package com.frostbyte.wrt.overlay

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL

/** Tujuan satu panggilan: provider + kunci + model (+ endpoint Worker). */
class AiTarget(val provider: String, val key: String, val model: String, val worker: String = "") {
    val label: String get() = AiEndpoint.label(provider)
    val url: URL get() = AiEndpoint.url(provider, worker)
    fun withModel(m: String) = AiTarget(provider, key, m, worker)

    companion object {
        fun primary(ctx: Context) = AiTarget(
            AiEndpoint.provider(ctx), AiPrefs.key(ctx), AiPrefs.model(ctx), AiPrefs.workerEndpoint(ctx)
        )

        /** Provider cadangan (kunci provider lain yang sudah disimpan pengguna), atau null. */
        fun fallback(ctx: Context): AiTarget? {
            val f = AiPrefs.fallback(ctx) ?: return null
            return if (f.provider == AiEndpoint.provider(ctx)) null else f
        }
    }
}

/** Galat HTTP dari provider. [body] = isi galat mentah (untuk memilih fitur yang diturunkan). */
class AiHttpException(val code: Int, message: String, val body: String = "") : RuntimeException(message)

/** Kaitan ke pemanggil: pembatalan, penyimpanan koneksi (agar Stop bisa memutusnya), dan pemberitahuan. */
interface AiHttpHooks {
    fun cancelled(): Boolean
    fun onConn(c: HttpURLConnection?)
    fun notice(msg: String)
}

/**
 * Lapisan HTTP bersama untuk agen, perencana, dan panel chat:
 *  - menunggu jaringan kembali (sebentar) sebelum mencoba;
 *  - coba ulang 429/5xx/408/putus dengan jeda eksponensial + acak, menghormati `Retry-After`;
 *  - 404 karena model mati: ambil daftar `/models`, pilih pengganti ([ModelResolver]), simpan, ulangi;
 *  - bila tujuan utama tetap gagal (kunci ditolak, saldo habis, atau gangguan terus-menerus),
 *    beralih ke provider cadangan bila ada.
 * 400/422 tidak dicoba ulang: dilempar ke pemanggil (agen memakainya untuk menurunkan fitur).
 */
object AiHttp {
    private const val ATTEMPTS = 3

    /** Koneksi berstatus 200 yang siap dibaca; pemanggil wajib `disconnect()`. */
    class Opened(val conn: HttpURLConnection, val target: AiTarget)

    fun backoffMs(attempt: Int, retryAfterSec: Int?, rnd: Double = Math.random()): Long =
        RetryPolicy.backoffMs(attempt, retryAfterSec, rnd)

    fun isTransient(code: Int) = RetryPolicy.isTransient(code)

    fun isFailover(code: Int) = RetryPolicy.isFailover(code)

    fun message(label: String, code: Int): String = when (code) {
        401 -> "API key $label ditolak (401)."
        402 -> "Saldo/kredit $label tidak cukup (402)."
        404 -> "Model tidak ditemukan (404)."
        429 -> "Terlalu banyak permintaan (429). Coba lagi sebentar."
        else -> "$label membalas $code"
    }

    private fun online(ctx: Context): Boolean = try {
        val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val nc = cm.getNetworkCapabilities(cm.activeNetwork)
        nc != null && nc.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
    } catch (_: Exception) {
        true
    }

    private fun sleep(ms: Long, h: AiHttpHooks) {
        val end = System.currentTimeMillis() + ms
        while (!h.cancelled() && System.currentTimeMillis() < end) Thread.sleep(50)
    }

    private fun waitOnline(ctx: Context, h: AiHttpHooks) {
        if (online(ctx)) return
        h.notice("📶 Tidak ada jaringan; menunggu sambungan kembali…")
        val end = System.currentTimeMillis() + 12_000L
        while (!h.cancelled() && !online(ctx) && System.currentTimeMillis() < end) Thread.sleep(500)
    }

    /**
     * Buka koneksi POST hingga berstatus 200. [body] dibuat PER tujuan (model dan fitur berbeda tiap
     * provider). [readTimeoutMs] untuk stream = batas DIAM antar potongan, bukan total.
     */
    fun open(ctx: Context, readTimeoutMs: Int, h: AiHttpHooks, body: (AiTarget) -> JSONObject): Opened {
        val targets = listOfNotNull(AiTarget.primary(ctx), AiTarget.fallback(ctx))
        var lastErr: RuntimeException = RuntimeException("Gagal menghubungi AI")
        for ((ti, t0) in targets.withIndex()) {
            var t = t0
            if (t.key.isBlank()) {
                lastErr = AiHttpException(401, "API key ${t.label} belum diisi.")
                continue
            }
            var healed = false
            var attempt = 0
            while (attempt < ATTEMPTS) {
                if (h.cancelled()) throw RuntimeException("dihentikan")
                waitOnline(ctx, h)
                val c = t.url.openConnection() as HttpURLConnection
                h.onConn(c)
                try {
                    c.requestMethod = "POST"
                    c.connectTimeout = 10_000
                    c.readTimeout = readTimeoutMs
                    c.doOutput = true
                    c.setRequestProperty("Content-Type", "application/json")
                    c.setRequestProperty("Authorization", "Bearer ${t.key}")
                    c.outputStream.use { it.write(body(t).toString().toByteArray(Charsets.UTF_8)) }
                    val code = c.responseCode
                    if (code == 200) return Opened(c, t)
                    val errBody = try { c.errorStream?.bufferedReader()?.readText().orEmpty().take(1500) } catch (_: Exception) { "" }
                    val retryAfter = c.getHeaderField("Retry-After")?.trim()?.toIntOrNull()
                    try { c.disconnect() } catch (_: Exception) {}
                    h.onConn(null)
                    val lb = errBody.lowercase()
                    val featureErr = lb.contains("tool") || lb.contains("function") || lb.contains("response_format") ||
                        lb.contains("image") || lb.contains("json")
                    when {
                        code == 404 && !healed && !featureErr -> {
                            healed = true
                            val m = heal(ctx, t)
                            if (m != null && m != t.model) {
                                h.notice("🔄 Model “${t.model}” tidak ada lagi; memakai “$m”.")
                                if (ti == 0) AiPrefs.setModel(ctx, m)
                                t = t.withModel(m)
                                continue // ulangi tanpa menghabiskan percobaan
                            }
                            lastErr = AiHttpException(404, "Model “${t.model}” tidak ditemukan di ${t.label}.", errBody)
                            break
                        }
                        isTransient(code) -> {
                            lastErr = AiHttpException(code, message(t.label, code), errBody)
                            attempt++
                            if (attempt < ATTEMPTS) sleep(backoffMs(attempt - 1, retryAfter), h)
                        }
                        isFailover(code) -> { // 401/402/403: percobaan ulang percuma; coba cadangan
                            lastErr = AiHttpException(code, message(t.label, code), errBody)
                            break
                        }
                        code == 404 -> {
                            lastErr = AiHttpException(404, message(t.label, 404), errBody)
                            if (featureErr) throw lastErr as AiHttpException
                            break
                        }
                        else -> throw AiHttpException(code, message(t.label, code), errBody)
                    }
                } catch (e: IOException) {
                    try { c.disconnect() } catch (_: Exception) {}
                    h.onConn(null)
                    if (h.cancelled()) throw e
                    lastErr = AiHttpException(0, "Koneksi ke ${t.label} terputus atau habis waktu. ${e.message ?: ""}".trim())
                    attempt++
                    if (attempt < ATTEMPTS) sleep(backoffMs(attempt - 1, null), h)
                }
            }
            if (ti < targets.size - 1) {
                h.notice("↪ ${t.label} bermasalah (${lastErr.message}); beralih ke ${targets[ti + 1].label}.")
            }
        }
        throw lastErr
    }

    private val modelCache = HashMap<String, Pair<Long, List<String>>>()

    /** Cari model pengganti lewat `/models`. Dipanggil dari thread latar. Null bila tak ada kandidat. */
    fun heal(ctx: Context, t: AiTarget): String? {
        val list = listModels(t) ?: return null
        return ModelResolver.pick(t.model, list)
    }

    private fun listModels(t: AiTarget): List<String>? {
        val ck = t.provider + "|" + t.worker
        synchronized(modelCache) {
            modelCache[ck]?.let { (at, l) -> if (System.currentTimeMillis() - at < 10 * 60_000L) return l }
        }
        return try {
            val c = URL(ModelResolver.listUrl(t.url.toString())).openConnection() as HttpURLConnection
            try {
                c.connectTimeout = 8_000
                c.readTimeout = 12_000
                c.setRequestProperty("Authorization", "Bearer ${t.key}")
                if (c.responseCode != 200) return null
                val l = ModelResolver.parseList(c.inputStream.bufferedReader().readText())
                if (l.isEmpty()) return null
                synchronized(modelCache) { modelCache[ck] = System.currentTimeMillis() to l }
                l
            } finally {
                try { c.disconnect() } catch (_: Exception) {}
            }
        } catch (_: Exception) {
            null
        }
    }
}
