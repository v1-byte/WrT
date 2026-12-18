package com.frostbyte.wrt.overlay

import android.content.Context
import java.io.File

/**
 * Pratinjau "sebelum / sesudah" untuk kartu persetujuan. Hanya membaca keadaan sekarang dan
 * menggambarkan akibat aksinya; tidak mengubah apa pun. Kembali null bila aksinya tidak
 * punya perubahan yang layak dipratinjau (gulir, kembali, dst.).
 */
object AiPreview {
    private const val SHOWN = 4

    class Step(
        val type: String,
        val id: Int,
        val text: String,
        val app: String,
        val page: String,
        val url: String,
        val label: String,
        val screenLabel: String,
        val onSystemScreen: Boolean,
    )

    fun build(ctx: Context, s: Step): Pair<String, String>? = when (s.type) {
        "trash_group" -> trashGroup(s.id)
        "restore_trash" -> restore(ctx, s.id)
        "delete_photos" -> deletePhotos(s.id)
        "install_apk" -> install(s.text)
        "shell" -> shell(ctx, s.text)
        "open_settings" -> "Layar sekarang:\n${s.screenLabel}" to "Layar pengaturan “${s.page}” terbuka.\nKamu yang mengubahnya."
        "app_info" -> "Layar sekarang:\n${s.screenLabel}" to "Info aplikasi “${s.app}” terbuka.\nKamu yang menekan tombolnya."
        "open_app" -> "Layar sekarang:\n${s.screenLabel}" to "Aplikasi “${s.app}” dibuka."
        "open_url" -> "Layar sekarang:\n${s.screenLabel}" to "Tautan terbuka:\n${s.url.take(80)}"
        "notifications" -> "Layar sekarang:\n${s.screenLabel}" to "Panel notifikasi terbuka."
        "quick_settings" -> "Layar sekarang:\n${s.screenLabel}" to "Panel pengaturan cepat terbuka.\nTanpa cadangan: perubahan langsung berlaku."
        "tap_xy" -> "${s.screenLabel}\nKetukan berdasarkan gambar" to
            "Mengetuk titik yang dipilih AI pada tangkapan layar.\nTanpa label: periksa penunjuk di layar." +
            (if (s.onSystemScreen) "\nTanpa cadangan: perubahan di layar sistem langsung berlaku." else "")
        "tap", "long_press" -> {
            val after = (if (s.type == "tap") "Mengetuk" else "Menekan lama") + " “${s.label.take(60)}”." +
                (if (s.onSystemScreen) "\nTanpa cadangan: perubahan di layar sistem langsung berlaku." else "")
            "${s.screenLabel}\nElemen: “${s.label.take(60)}”" to after
        }
        "type" -> "${s.screenLabel}\nKolom: “${s.label.take(60)}”" to "Kolom diisi:\n“${s.text.take(80)}”" +
            (if (s.onSystemScreen) "\nTanpa cadangan." else "")
        "submit" -> "${s.screenLabel}\nKolom: “${s.label.take(60)}”" to "Enter/cari ditekan di kolom itu."
        else -> null
    }

    private fun names(list: List<String>): String {
        val shown = list.take(SHOWN).joinToString("\n") { "• $it" }
        return if (list.size > SHOWN) shown + "\n• … +${list.size - SHOWN} lainnya" else shown
    }

    private fun trashGroup(id: Int): Pair<String, String>? {
        val files = Cleanup.groupFileNames(id)
        if (files.isEmpty()) return null
        val total = files.sumOf { it.second }
        return ("📁 Unduhan\n" + names(files.map { it.first }) + "\n${files.size} file, ${Cleanup.fmt(total)}") to
            ("📁 Unduhan\n(file ini tidak ada lagi)\n🗑 Tong WRT\n+${files.size} file, bisa dipulihkan")
    }

    private fun restore(ctx: Context, n: Int): Pair<String, String>? {
        val (name, folder, size) = Cleanup.trashPreview(ctx, n) ?: return null
        return "🗑 Tong WRT\n• $name (${Cleanup.fmt(size)})" to
            ("📁 ${folder.substringAfterLast('/').ifBlank { folder }}\n• $name\n(diberi akhiran angka bila nama sudah ada)")
    }

    private fun deletePhotos(id: Int): Pair<String, String>? {
        val n = Cleanup.photoNames(id)
        if (n.isEmpty()) return null
        return ("🖼 Galeri\n" + names(n) + "\n${n.size} foto") to
            "Dialog sistem meminta konfirmasi.\nBila kamu setuju: terhapus permanen, TANPA cadangan."
    }

    private fun install(name: String): Pair<String, String> =
        ("📥 Unduhan\n• ${name.take(60)} (${Cleanup.describeApk(name)})\nBelum terpasang") to
            "Pemasang sistem dibuka.\nTerpasang hanya jika kamu menekan Instal."

    private fun fileState(d: File, rel: String): String {
        val f = File(d, rel)
        return when {
            f.isFile -> "$rel (${ShellSandbox.size(f.length())})"
            f.isDirectory -> "$rel/ (folder)"
            else -> "$rel (belum ada)"
        }
    }

    private fun shell(ctx: Context, line: String): Pair<String, String>? {
        val parts = line.trim().split(Regex("\\s+"))
        val cmd = parts.firstOrNull().orEmpty()
        if (cmd !in ShellSandbox.WRITE) return null
        val d = ShellSandbox.dir(ctx)
        val args = parts.drop(1).filterNot { it.startsWith("-") }
        val before = args.take(SHOWN).joinToString("\n") { "• " + fileState(d, it) }.ifBlank { "(sandbox)" }
        val after = when (cmd) {
            "rm" -> "Dihapus dari sandbox.\nCadangan masuk ke tong WRT."
            "mv" -> "Dipindah/diganti nama:\n${args.take(2).joinToString(" → ")}\nCadangan ke tong WRT."
            "cp" -> "Disalin:\n${args.take(2).joinToString(" → ")}\nTujuan yang tertimpa dicadangkan."
            "mkdir" -> "Folder dibuat:\n${args.take(SHOWN).joinToString("\n") { "• $it" }}"
            else -> "Berkas dibuat/diperbarui waktunya:\n${args.take(SHOWN).joinToString("\n") { "• $it" }}"
        }
        return "📂 Sandbox\n$before" to after
    }
}
