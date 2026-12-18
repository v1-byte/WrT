package com.frostbyte.wrt.overlay

import android.content.Context
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * Shell sandbox untuk agen AICC. Aturannya sama dengan `lib/services/shell_sandbox.dart`
 * (dipakai Kopilot lewat /sh): perintah dari daftar izin, dijalankan langsung dari /system/bin
 * TANPA shell, hanya di folder sandbox. Persetujuan pengguna diminta di AiAgent sebelum [run].
 */
object ShellSandbox {
    val ALLOWED = setOf(
        "ls", "cat", "head", "tail", "wc", "grep", "sha256sum", "md5sum", "stat", "du",
        "df", "date", "id", "uname", "getprop", "echo", "mkdir", "touch", "cp", "mv", "rm",
    )
    const val MAX_FILES = 200
    const val MAX_BYTES = 10L * 1024 * 1024
    private const val MAX_OUT = 4000
    private const val LIMIT_SECONDS = 10L

    /** Perintah yang menulis ke sandbox (tingkat 🟡: dicadangkan dulu ke tong WRT). */
    val WRITE = setOf("mkdir", "touch", "cp", "mv", "rm")

    fun firstWord(line: String): String = line.trim().split(Regex("\\s+")).firstOrNull().orEmpty()

    fun isWrite(line: String): Boolean = firstWord(line) in WRITE

    private val BAD_CHARS = Regex("""[;&|<>${'$'}`\\"'*?\n\r~()]""")
    private val OPTION = Regex("""^-[A-Za-z0-9-]+(?:=.*)?$""")

    /** Null bila perintah boleh dijalankan; selain itu alasan penolakan (bahasa Indonesia). */
    fun check(line: String): String? {
        val input = line.trim()
        if (input.isEmpty()) return "Perintah kosong."
        if (input.length > 1000) return "Perintah terlalu panjang."
        if (BAD_CHARS.containsMatchIn(input)) return "Karakter shell tidak diizinkan."
        val parts = input.split(Regex("\\s+"))
        if (parts.first() !in ALLOWED) return "Perintah tidak ada di daftar izin: ${parts.first()}"
        for (a in parts.drop(1)) {
            if (a.startsWith("/") || a.split("/").contains("..") || a.contains("=/") ||
                (a.startsWith("-") && a.contains("/"))
            ) return "Hanya jalur di dalam folder sandbox: $a"
            if (a.startsWith("-") && !OPTION.matches(a)) return "Opsi tidak valid: $a"
        }
        return null
    }

    /**
     * Folder sandbox yang sama dengan yang dipakai Flutter (`getApplicationDocumentsDirectory()/sandbox`,
     * yaitu `app_flutter/sandbox` di dalam folder data aplikasi). Dibuat bila belum ada.
     */
    fun dir(ctx: Context): File =
        File(File(ctx.applicationInfo.dataDir, "app_flutter"), "sandbox").apply { mkdirs() }

    class Usage(val files: Int, val bytes: Long) {
        val withinQuota: Boolean get() = files <= MAX_FILES && bytes <= MAX_BYTES
        fun describe(): String = "$files/$MAX_FILES berkas, ${size(bytes)}/10 MB"
    }

    fun measure(dir: File): Usage {
        var files = 0
        var bytes = 0L
        if (!dir.exists()) return Usage(0, 0)
        dir.walkTopDown().onEnter { !isLink(it) }.forEach { f ->
            if (f != dir && isLink(f)) files++
            else if (f.isFile) { files++; bytes += f.length() }
        }
        return Usage(files, bytes)
    }

    /** Tautan simbolik (tanpa java.nio, karena minSdk 23): jalur kanonik berbeda dari jalur aslinya. */
    private fun isLink(f: File): Boolean = try {
        val parent = f.absoluteFile.parentFile
        if (parent == null) false else File(parent.canonicalFile, f.name).let { it.canonicalPath != it.absolutePath }
    } catch (_: Exception) { false }

    fun size(b: Long): String = when {
        b < 1024 -> "$b B"
        b < 1048576 -> String.format(java.util.Locale.US, "%.1f KB", b / 1024.0)
        else -> String.format(java.util.Locale.US, "%.1f MB", b / 1048576.0)
    }

    /** File di dalam sandbox untuk argumen relatif [rel]; null bila keluar dari sandbox atau tautan simbolik. */
    private fun inSandbox(d: File, rel: String): File? {
        return try {
            val f = File(d, rel)
            val root = d.canonicalPath + File.separator
            if (isLink(f) || !(f.canonicalPath + File.separator).startsWith(root)) null else f
        } catch (_: Exception) { null }
    }

    private fun filesUnder(f: File): List<File> =
        if (f.isFile) listOf(f) else if (f.isDirectory) f.walkTopDown().filter { it.isFile }.toList() else emptyList()

    /**
     * Berkas sandbox yang akan tertimpa atau hilang oleh perintah penulis [line]: itulah yang
     * dicadangkan ke tong WRT sebelum perintah jalan. mkdir/touch tidak menghilangkan isi, jadi kosong.
     */
    fun affectedFiles(ctx: Context, line: String): List<File> {
        val parts = line.trim().split(Regex("\\s+"))
        val cmd = parts.firstOrNull().orEmpty()
        if (cmd != "cp" && cmd != "mv" && cmd != "rm") return emptyList()
        val d = dir(ctx)
        val opts = parts.drop(1).filter { it.startsWith("-") }
        val args = parts.drop(1).filterNot { it.startsWith("-") }
        val recursive = opts.any { !it.startsWith("--") && (it.contains('r') || it.contains('R')) } ||
            opts.any { it == "--recursive" }
        val out = LinkedHashSet<File>()
        fun addTarget(rel: String, deep: Boolean) {
            val f = inSandbox(d, rel) ?: return
            if (f.isFile) out.add(f) else if (deep && f.isDirectory) out.addAll(filesUnder(f))
        }
        when (cmd) {
            "rm" -> args.forEach { addTarget(it, recursive) }
            "mv" -> args.forEach { addTarget(it, true) }
            "cp" -> {
                val dest = args.lastOrNull()
                if (dest != null) {
                    val df = inSandbox(d, dest)
                    if (df != null && df.isDirectory) {
                        // cp a b dir: berkas dir/a dan dir/b akan tertimpa bila sudah ada.
                        args.dropLast(1).forEach { src -> addTarget(dest + "/" + src.substringAfterLast('/'), false) }
                    } else {
                        addTarget(dest, false)
                    }
                }
            }
        }
        return out.toList()
    }

    /** Teks persetujuan yang tampil ke pengguna. */
    fun describe(ctx: Context, line: String): String {
        val u = measure(dir(ctx))
        return "Jalankan di sandbox (tanpa shell): ${line.trim()}\nKuota: ${u.describe()}. Perintah yang menulis dapat mengubah berkas sandbox; berkas yang tertimpa/hilang dicadangkan ke tong WRT dulu."
    }

    /**
     * Jalankan [line] yang sudah disetujui. Memeriksa ulang aturan dan kuota, membatasi waktu (10 dtk)
     * dan keluaran (4000 karakter). Dipanggil dari thread agen, bukan thread utama.
     */
    fun run(ctx: Context, line: String): String {
        check(line)?.let { return "Ditolak: $it" }
        val d = dir(ctx)
        val before = measure(d)
        if (!before.withinQuota) {
            return "Kuota sandbox terlampaui (${before.describe()}). Hapus berkas sebelum menjalankan perintah."
        }
        // Tingkat 🟡: cadangkan dulu berkas yang akan tertimpa/hilang. Cadangan gagal = perintah batal.
        var backedUp = 0
        if (isWrite(line)) {
            val targets = affectedFiles(ctx, line)
            if (targets.size > MAX_FILES) return "Ditolak: perintah menyentuh terlalu banyak berkas (${targets.size})."
            for (f in targets) {
                if (!CleanupTrash.backup(ctx, f)) {
                    return "Ditolak: cadangan ${f.name} ke tong WRT gagal, perintah tidak dijalankan."
                }
                backedUp++
            }
        }
        val parts = line.trim().split(Regex("\\s+"))
        val pb = ProcessBuilder(listOf("/system/bin/${parts.first()}") + parts.drop(1))
            .directory(d)
            .redirectErrorStream(true)
        pb.environment().apply { clear(); put("PATH", "/system/bin"); put("HOME", d.absolutePath) }
        val p = try { pb.start() } catch (e: Exception) { return "Galat: ${e.message}" }
        try { p.outputStream.close() } catch (_: Exception) {}
        val out = StringBuilder()
        val reader = Thread {
            try {
                p.inputStream.bufferedReader(Charsets.UTF_8).use { r ->
                    val buf = CharArray(512)
                    while (true) {
                        val n = r.read(buf)
                        if (n < 0) break
                        synchronized(out) {
                            val left = MAX_OUT - out.length
                            if (left > 0) out.append(buf, 0, minOf(n, left))
                        }
                    }
                }
            } catch (_: Exception) {}
        }.apply { isDaemon = true; start() }
        val finished = p.waitFor(LIMIT_SECONDS, TimeUnit.SECONDS)
        if (!finished) p.destroyForcibly()
        reader.join(500)
        val code = if (finished) p.exitValue().toString() else "-"
        var note = if (finished) "kode keluar $code" else "batas waktu"
        val after = measure(d)
        if (!after.withinQuota) {
            note += "; PERINGATAN: melewati kuota sandbox (${after.describe()}), perintah berikutnya diblokir sampai berkas dihapus"
        }
        if (backedUp > 0) note += "; cadangan: $backedUp berkas ke tong WRT"
        val text = synchronized(out) { out.toString() }
        return "$text\n[$note]"
    }
}
