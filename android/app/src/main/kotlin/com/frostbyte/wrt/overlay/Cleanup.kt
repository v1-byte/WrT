package com.frostbyte.wrt.overlay

import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.IntentSender
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.Locale

/** Kelompok kandidat pembersihan dari pemindaian Unduhan (hanya membaca). */
data class CleanupGroup(val id: Int, val title: String, val files: List<File>) {
    val bytes: Long get() = files.sumOf { it.length() }
}

/** Kelompok foto di galeri. Penghapusan dilakukan lewat dialog sistem, bukan langsung. */
data class PhotoGroup(val id: Int, val title: String, val uris: List<Uri>, val names: List<String>, val bytes: Long)

/**
 * Fitur kebersihan AICC: pindai Unduhan dan galeri, pindahkan file ke tong WRT, pasang APK
 * lewat pemasang sistem, dan hapus foto lewat dialog hapus sistem. Tidak ada penghapusan
 * permanen oleh WRT sendiri. Hanya berjalan di Android 11 ke atas (izin akses semua file).
 */
object Cleanup {
    const val MAX_FILES_PER_TASK = 50
    const val MAX_BYTES_PER_TASK = 500L * 1024 * 1024
    const val MAX_PHOTOS_PER_TASK = 100
    private const val MAX_PHOTOS_PER_GROUP = 100
    private const val LARGE_BYTES = 100L * 1024 * 1024
    private const val OLD_MS = 90L * 24 * 60 * 60 * 1000
    private const val LIST_SHOWN = 5

    private val lock = Any()
    private var groups: List<CleanupGroup> = emptyList()
    private var trashNames: List<String> = emptyList()
    private var photoGroups: List<PhotoGroup> = emptyList()

    /** Izin "Akses ke semua file" hanya bisa diaktifkan pengguna di pengaturan Android. */
    fun hasAllFilesAccess(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && Environment.isExternalStorageManager()

    private fun downloadsDir(): File =
        Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)

    /** Pindai Unduhan. Hanya membaca; tidak mengubah apa pun. */
    fun scan(): List<CleanupGroup> {
        val root = downloadsDir()
        if (!root.isDirectory) return emptyList()
        val files = root.walkTopDown().maxDepth(3).filter { it.isFile }.toList()
        val now = System.currentTimeMillis()
        val apks = files.filter { it.name.endsWith(".apk", ignoreCase = true) }
        // Android tidak mencatat waktu buka file untuk aplikasi biasa, jadi yang dipakai waktu ubah.
        val large = files.filter {
            !it.name.endsWith(".apk", ignoreCase = true) &&
                it.length() >= LARGE_BYTES && now - it.lastModified() >= OLD_MS
        }
        val out = mutableListOf<CleanupGroup>()
        if (apks.isNotEmpty()) out += CleanupGroup(out.size + 1, "APK di Unduhan", apks)
        if (large.isNotEmpty()) {
            out += CleanupGroup(out.size + 1, "File besar (≥100 MB) tidak diubah 90 hari", large)
        }
        return out
    }

    /** Pindai Unduhan lalu simpan hasilnya untuk nomor kelompok dan nomor tong. */
    fun scanAndRemember(ctx: Context): String {
        if (!hasAllFilesAccess()) return NO_ACCESS
        val found = scan()
        val trash = CleanupTrash.list(ctx)
        synchronized(lock) {
            groups = found
            trashNames = trash.map { it.optString("name") }
        }
        val sb = StringBuilder("Hasil pindai Unduhan (hanya membaca, belum ada yang diubah):")
        if (found.isEmpty()) sb.append("\nTidak ada kandidat.")
        for (g in found) sb.append("\n[${g.id}] ${g.title}: ${g.files.size} file, ${fmt(g.bytes)}")
        sb.append("\nTong WRT: ${trash.size} file (${fmt(trash.sumOf { it.optLong("size") })}).")
        trash.take(20).forEachIndexed { i, o ->
            sb.append("\n  #${i + 1} ${o.optString("orig").substringAfterLast('/')}")
        }
        if (found.isNotEmpty()) sb.append("\nPindahkan ke tong dengan trash_group dan nomor kelompok.")
        return sb.toString()
    }

    fun group(id: Int): CleanupGroup? = synchronized(lock) { groups.firstOrNull { it.id == id } }

    /** Kelompok dari pindai terakhir, untuk daftar persetujuan di menu AICC. Hanya dibaca. */
    fun currentGroups(): List<CleanupGroup> = synchronized(lock) { groups }

    /**
     * Pindahkan satu kelompok ke tong atas persetujuan pengguna lewat tombol di menu AICC,
     * bukan lewat AI. Batas per tugas sama dengan trash_group: salin, verifikasi, baru hapus asal.
     */
    fun trashGroupNow(ctx: Context, id: Int): String {
        val g = group(id) ?: return "Kelompok [$id] tidak ada. Pindai Unduhan lagi."
        if (g.files.size > MAX_FILES_PER_TASK || g.bytes > MAX_BYTES_PER_TASK) {
            return "Ditolak: melewati batas ($MAX_FILES_PER_TASK file / ${fmt(MAX_BYTES_PER_TASK)}). " +
                "Kelompok ini tidak diproses."
        }
        var moved = 0
        var bytes = 0L
        var failed = 0
        for (f in g.files) {
            val size = f.length()
            if (CleanupTrash.move(ctx, f)) {
                moved++
                bytes += size
            } else {
                failed++
            }
        }
        forget(id)
        return "Dipindah ke tong WRT: $moved file (${fmt(bytes)})" +
            if (failed > 0) ", gagal $failed file." else "."
    }

    /** Kelompok yang sudah dipindahkan tidak boleh diproses dua kali. */
    fun forget(id: Int) {
        synchronized(lock) { groups = groups.filterNot { it.id == id } }
    }

    fun describeGroup(id: Int): String =
        group(id)?.let { "${it.title}: ${it.files.size} file, ${fmt(it.bytes)}" + detail(it.files.map { f -> f.name }) }
            ?: "kelompok [$id] tidak ada"

    /** Entri tong bernomor [n] (dari pindai terakhir) untuk pratinjau pemulihan: (nama asli, folder asal, ukuran). */
    fun trashPreview(ctx: Context, n: Int): Triple<String, String, Long>? {
        val name = synchronized(lock) { trashNames.getOrNull(n - 1) } ?: return null
        val o = CleanupTrash.list(ctx).firstOrNull { it.optString("name") == name } ?: return null
        val orig = File(o.optString("orig"))
        return Triple(orig.name, orig.parent ?: "", o.optLong("size"))
    }

    /** Nama berkas di kelompok pindai [id] (untuk pratinjau). */
    fun groupFileNames(id: Int): List<Pair<String, Long>> =
        group(id)?.files?.map { it.name to it.length() } ?: emptyList()

    /** Nama foto di kelompok [id] (untuk pratinjau). */
    fun photoNames(id: Int): List<String> = photoGroup(id)?.names ?: emptyList()

    fun restoreByNumber(ctx: Context, n: Int): String {
        val name = synchronized(lock) { trashNames.getOrNull(n - 1) }
            ?: return "Nomor tong #$n tidak ada. Jalankan scan_cleanup dulu."
        return CleanupTrash.restore(ctx, name)
    }

    /** Pasang APK dari Unduhan lewat pemasang sistem. Pemasangan tetap menunggu tekanan Instal. */
    fun installApk(ctx: Context, name: String): String {
        val src = File(downloadsDir(), name)
        if (!name.endsWith(".apk", ignoreCase = true) || !src.isFile) {
            return "APK “$name” tidak ada di Unduhan."
        }
        val dir = File(ctx.cacheDir, "install_wrt").apply { mkdirs() }
        val copy = File(dir, src.name)
        return try {
            src.copyTo(copy, overwrite = true)
            val uri = FileProvider.getUriForFile(ctx, "${ctx.packageName}.fileprovider", copy)
            ctx.startActivity(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, "application/vnd.android.package-archive")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            "Pemasang sistem dibuka untuk “$name”. Pemasangan hanya berjalan jika kamu menekan Instal di layar sistem."
        } catch (e: Exception) {
            copy.delete()
            "Gagal membuka pemasang: ${e.message ?: e.javaClass.simpleName}"
        }
    }

    fun describeApk(name: String): String {
        val f = File(downloadsDir(), name)
        return if (f.isFile) fmt(f.length()) else "tidak ditemukan"
    }

    /** Pindai galeri: tangkapan layar > 30 hari dan gambar WhatsApp > 90 hari. Hanya membaca. */
    fun scanPhotos(ctx: Context): List<PhotoGroup> {
        val defs = listOf(
            Triple("Tangkapan layar lebih dari 30 hari", "Screenshots", 30),
            Triple("Gambar WhatsApp lebih dari 90 hari", "WhatsApp Images", 90),
        )
        val out = mutableListOf<PhotoGroup>()
        for ((title, bucket, days) in defs) {
            val (uris, names, bytes) = queryBucket(ctx, bucket, days)
            if (uris.isNotEmpty()) out += PhotoGroup(out.size + 1, title, uris, names, bytes)
        }
        return out
    }

    private fun queryBucket(ctx: Context, bucket: String, olderThanDays: Int): Triple<List<Uri>, List<String>, Long> {
        val uris = mutableListOf<Uri>()
        val names = mutableListOf<String>()
        var bytes = 0L
        val cutoff = System.currentTimeMillis() / 1000 - olderThanDays * 86400L
        val projection = arrayOf(
            MediaStore.Images.Media._ID,
            MediaStore.Images.Media.DISPLAY_NAME,
            MediaStore.Images.Media.SIZE,
        )
        val args = Bundle().apply {
            putString(
                ContentResolver.QUERY_ARG_SQL_SELECTION,
                "${MediaStore.Images.Media.BUCKET_DISPLAY_NAME} = ? AND ${MediaStore.Images.Media.DATE_ADDED} < ?"
            )
            putStringArray(ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS, arrayOf(bucket, cutoff.toString()))
            putStringArray(ContentResolver.QUERY_ARG_SORT_COLUMNS, arrayOf(MediaStore.Images.Media.DATE_ADDED))
            putInt(ContentResolver.QUERY_ARG_SORT_DIRECTION, ContentResolver.QUERY_SORT_DIRECTION_ASCENDING)
            putInt(ContentResolver.QUERY_ARG_LIMIT, MAX_PHOTOS_PER_GROUP)
        }
        ctx.contentResolver.query(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, projection, args, null)?.use { c ->
            val idCol = c.getColumnIndexOrThrow(MediaStore.Images.Media._ID)
            val nameCol = c.getColumnIndexOrThrow(MediaStore.Images.Media.DISPLAY_NAME)
            val sizeCol = c.getColumnIndexOrThrow(MediaStore.Images.Media.SIZE)
            while (c.moveToNext()) {
                uris += ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, c.getLong(idCol))
                names += c.getString(nameCol) ?: "?"
                bytes += c.getLong(sizeCol)
            }
        }
        return Triple(uris, names, bytes)
    }

    /** Pindai galeri lalu simpan hasilnya untuk nomor kelompok foto. */
    fun scanPhotosAndRemember(ctx: Context): String {
        if (!hasAllFilesAccess()) return NO_ACCESS
        val found = scanPhotos(ctx)
        synchronized(lock) { photoGroups = found }
        val sb = StringBuilder("Hasil pindai galeri (hanya membaca, belum ada yang diubah):")
        if (found.isEmpty()) sb.append("\nTidak ada kandidat.")
        for (g in found) sb.append("\n[${g.id}] ${g.title}: ${g.uris.size} foto, ${fmt(g.bytes)}")
        if (found.isNotEmpty()) sb.append("\nHapus dengan delete_photos dan nomor kelompok (dialog sistem meminta konfirmasi).")
        return sb.toString()
    }

    fun photoGroup(id: Int): PhotoGroup? = synchronized(lock) { photoGroups.firstOrNull { it.id == id } }

    fun forgetPhoto(id: Int) {
        synchronized(lock) { photoGroups = photoGroups.filterNot { it.id == id } }
    }

    fun describePhotoGroup(id: Int): String =
        photoGroup(id)?.let { "${it.title}: ${it.uris.size} foto, ${fmt(it.bytes)}" + detail(it.names) }
            ?: "kelompok foto [$id] tidak ada"

    /** Buka dialog hapus sistem untuk [uris]. Mengembalikan null bila dialog berhasil dibuka. */
    fun openPhotoDelete(ctx: Context, uris: List<Uri>): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            return "Hapus foto lewat dialog sistem butuh Android 11 ke atas."
        }
        return try {
            val sender: IntentSender = MediaStore.createDeleteRequest(ctx.contentResolver, uris).intentSender
            ctx.startIntentSender(sender, Intent().addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), 0, 0, 0)
            null
        } catch (e: Exception) {
            "Gagal membuka dialog hapus: ${e.message ?: e.javaClass.simpleName}"
        }
    }

    private fun detail(names: List<String>): String {
        if (names.isEmpty()) return ""
        val shown = names.take(LIST_SHOWN).joinToString("") { "\n • $it" }
        return if (names.size > LIST_SHOWN) shown + "\n • … +${names.size - LIST_SHOWN} lainnya" else shown
    }

    private const val NO_ACCESS =
        "Izin Akses ke semua file belum aktif. Minta pengguna mengaktifkannya di Pengaturan Android: " +
            "Aplikasi → WRT → Izin → Akses ke semua file (Android 11 ke atas)."

    fun fmt(bytes: Long): String = when {
        bytes >= (1L shl 30) -> String.format(Locale.US, "%.1f GB", bytes / 1073741824.0)
        bytes >= (1L shl 20) -> String.format(Locale.US, "%.1f MB", bytes / 1048576.0)
        else -> String.format(Locale.US, "%.0f KB", bytes / 1024.0)
    }
}

/**
 * Tong WRT: file yang dipindahkan dari Unduhan disimpan di dalam data aplikasi dan bisa
 * dipulihkan. Indeksnya disimpan sebagai JSON di folder yang sama.
 */
object CleanupTrash {
    private const val DIR = "tong_wrt"
    private const val INDEX = "index.json"

    private fun dir(ctx: Context): File = File(ctx.filesDir, DIR).apply { mkdirs() }

    private fun readIndex(ctx: Context): JSONArray {
        val f = File(dir(ctx), INDEX)
        return try {
            JSONArray(if (f.isFile) f.readText() else "[]")
        } catch (_: Exception) {
            JSONArray()
        }
    }

    private fun writeIndex(ctx: Context, arr: JSONArray) {
        File(dir(ctx), INDEX).writeText(arr.toString())
    }

    /** Isi tong, terbaru dulu. */
    @Synchronized
    fun list(ctx: Context): List<JSONObject> {
        val arr = readIndex(ctx)
        return (arr.length() - 1 downTo 0).mapNotNull { arr.optJSONObject(it) }
    }

    /** Salin [src] ke tong, verifikasi ukurannya, baru hapus asal. Gagal berarti asal tetap utuh. */
    @Synchronized
    fun move(ctx: Context, src: File): Boolean {
        if (!src.isFile) return false
        val name = "${System.currentTimeMillis()}_${src.name}"
        val dst = File(dir(ctx), name)
        try {
            src.copyTo(dst, overwrite = false)
            if (dst.length() != src.length() || !src.delete()) {
                dst.delete()
                return false
            }
        } catch (_: Exception) {
            dst.delete()
            return false
        }
        val arr = readIndex(ctx)
        arr.put(
            JSONObject()
                .put("name", name)
                .put("orig", src.absolutePath)
                .put("size", dst.length())
                .put("at", System.currentTimeMillis())
        )
        writeIndex(ctx, arr)
        return true
    }

    /**
     * Cadangan: salin [src] ke tong dan catat di indeks, TANPA menghapus asal. Dipakai langkah 🟡
     * yang akan menimpa atau menghapus berkas (mis. perintah sandbox). Asal tidak disentuh;
     * gagal berarti tidak ada entri dan pemanggil harus membatalkan langkahnya.
     */
    @Synchronized
    fun backup(ctx: Context, src: File): Boolean {
        if (!src.isFile) return false
        val name = "${System.currentTimeMillis()}_${src.name}"
        val dst = File(dir(ctx), name)
        try {
            src.copyTo(dst, overwrite = false)
            if (dst.length() != src.length()) {
                dst.delete()
                return false
            }
        } catch (_: Exception) {
            dst.delete()
            return false
        }
        val arr = readIndex(ctx)
        arr.put(
            JSONObject()
                .put("name", name)
                .put("orig", src.absolutePath)
                .put("size", dst.length())
                .put("at", System.currentTimeMillis())
                .put("backup", true)
        )
        writeIndex(ctx, arr)
        return true
    }

    /** Nama semua entri tong saat ini. Selisih sebelum/sesudah sebuah langkah = entri yang dibuat langkah itu. */
    @Synchronized
    fun names(ctx: Context): Set<String> = list(ctx).map { it.optString("name") }.toSet()

    /**
     * Urungkan satu langkah: pulihkan entri [name]. Cadangan (berkas yang ditimpa atau dihapus perintah
     * sandbox) menimpa berkas di lokasi asal; berkas yang dipindah ke tong kembali ke asalnya, atau diberi
     * akhiran angka bila lokasinya sudah terisi. Berhasil bila hasilnya diawali "Dipulihkan".
     */
    @Synchronized
    fun undo(ctx: Context, name: String): String {
        val o = list(ctx).firstOrNull { it.optString("name") == name } ?: return "Sudah tidak ada di tong."
        return restore(ctx, name, overwrite = o.optBoolean("backup", false))
    }

    /** Pulihkan entri [name] ke lokasi asalnya. Bila lokasi itu sudah terisi, diberi akhiran angka (atau ditimpa bila [overwrite]). */
    @Synchronized
    fun restore(ctx: Context, name: String, overwrite: Boolean = false): String {
        val arr = readIndex(ctx)
        var idx = -1
        for (i in 0 until arr.length()) {
            if (arr.optJSONObject(i)?.optString("name") == name) {
                idx = i
                break
            }
        }
        if (idx < 0) return "Berkas tidak ada di tong."
        val src = File(dir(ctx), name)
        if (!src.isFile) return "Berkas di tong sudah hilang."
        val orig = File(arr.getJSONObject(idx).optString("orig"))
        val parent = orig.parentFile ?: return "Lokasi asal tidak valid."
        parent.mkdirs()
        var dst = orig
        var n = 1
        val base = orig.nameWithoutExtension
        val ext = if (orig.extension.isEmpty()) "" else "." + orig.extension
        while (!overwrite && dst.exists()) {
            dst = File(parent, "$base (${n++})$ext")
        }
        if (overwrite && dst.exists()) {
            // Menimpa berkas yang ada: salin ke berkas sementara dulu, baru ganti, supaya galat di tengah jalan
            // tidak merusak berkas asli.
            val tmp = File(parent, ".${dst.name}.wrt_undo")
            try {
                src.copyTo(tmp, overwrite = true)
                if (tmp.length() != src.length() || !tmp.renameTo(dst)) {
                    tmp.delete()
                    return "Gagal memulihkan: berkas asal tidak bisa diganti. Cadangan tetap ada di tong."
                }
                src.delete()
            } catch (e: Exception) {
                tmp.delete()
                return "Gagal memulihkan: ${e.message ?: e.javaClass.simpleName}"
            }
        } else try {
            src.copyTo(dst, overwrite = false)
            if (dst.length() != src.length() || !src.delete()) {
                dst.delete()
                return "Gagal memulihkan: ukuran berbeda atau berkas tong tidak bisa dihapus."
            }
        } catch (e: Exception) {
            dst.delete()
            return "Gagal memulihkan: ${e.message ?: e.javaClass.simpleName}"
        }
        val out = JSONArray()
        for (i in 0 until arr.length()) if (i != idx) out.put(arr.get(i))
        writeIndex(ctx, out)
        return "Dipulihkan ke ${dst.absolutePath}"
    }
}
