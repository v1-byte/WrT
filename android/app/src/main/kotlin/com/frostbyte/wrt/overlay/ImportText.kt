package com.frostbyte.wrt.overlay

import java.io.ByteArrayOutputStream
import java.io.InputStream

/**
 * Membaca berkas impor EME menjadi teks. Murni (tanpa API Android) supaya aturannya bisa diuji lewat JVM.
 *
 * Aturan: batas ukuran dibaca bertahap (berkas raksasa tidak dimuat penuh), penanda BOM dibuang, dan berkas biner
 * (ada byte NUL di awal) ditolak dengan pesan yang jelas, bukan diteruskan ke peta sebagai teks rusak.
 */
internal object ImportText {
    /** Batas baca. Database sel per negara bisa besar; selebihnya disaring di [CellDbImport]. */
    const val MAX_BYTES = 16 * 1024 * 1024

    /** Pesan bila HP tidak punya aplikasi pemilih berkas; peta lalu beralih ke papan klip. */
    const val NO_PICKER = "Tidak ada aplikasi pemilih berkas di HP ini."

    sealed class Result {
        data class Ok(val text: String) : Result()
        data class Fail(val message: String) : Result()
    }

    fun read(input: InputStream, maxBytes: Int = MAX_BYTES): Result {
        val out = ByteArrayOutputStream()
        val buf = ByteArray(16 * 1024)
        var total = 0
        while (true) {
            val n = input.read(buf)
            if (n < 0) break
            total += n
            if (total > maxBytes) {
                return Result.Fail("Berkas terlalu besar (batas ${maxBytes / (1024 * 1024)} MB). Potong dulu menjadi bagian yang lebih kecil.")
            }
            out.write(buf, 0, n)
        }
        return decode(out.toByteArray())
    }

    fun decode(bytes: ByteArray): Result {
        if (bytes.isEmpty()) return Result.Fail("Berkas kosong.")
        val head = minOf(bytes.size, 4096)
        for (i in 0 until head) {
            if (bytes[i].toInt() == 0) return Result.Fail("Berkas ini bukan teks. Pilih berkas CSV atau JSON.")
        }
        var start = 0
        if (bytes.size >= 3 && bytes[0] == 0xEF.toByte() && bytes[1] == 0xBB.toByte() && bytes[2] == 0xBF.toByte()) start = 3
        val text = String(bytes, start, bytes.size - start, Charsets.UTF_8)
        return if (text.isBlank()) Result.Fail("Berkas kosong.") else Result.Ok(text)
    }
}
