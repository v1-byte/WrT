package com.frostbyte.wrt.overlay

/** Kebijakan coba ulang dan alih-provider [AiHttp]; murni agar bisa diuji di JVM. */
object RetryPolicy {
    const val MAX_RETRY_AFTER_MS = 15_000L

    /** Jeda sebelum percobaan berikutnya: `Retry-After` bila ada (maks 15 dtk), kalau tidak 1,2,4,8,16 dtk + acak <0,5 dtk. */
    fun backoffMs(attempt: Int, retryAfterSec: Int?, rnd: Double): Long {
        if (retryAfterSec != null && retryAfterSec > 0) return minOf(retryAfterSec * 1000L, MAX_RETRY_AFTER_MS)
        val base = 1000L shl attempt.coerceIn(0, 4)
        return minOf(base + (rnd * 500).toLong(), MAX_RETRY_AFTER_MS)
    }

    /** Galat sementara: layak dicoba ulang ke penyedia yang sama. */
    fun isTransient(code: Int) = code == 408 || code == 429 || code in 500..599

    /** Galat yang masuk akal diselesaikan penyedia lain (kunci/saldo/akses atau gangguan), bukan salah permintaan. */
    fun isFailover(code: Int) = code == 401 || code == 402 || code == 403 || isTransient(code)
}
