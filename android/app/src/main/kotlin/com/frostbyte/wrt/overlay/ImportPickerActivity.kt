package com.frostbyte.wrt.overlay

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Pemilih berkas untuk Impor data di peta EME. Jendela overlay tidak bisa memanggil pemilih berkas,
 * jadi activity tembus pandang ini membukanya, membaca berkas yang dipilih, menyerahkan teksnya lewat
 * [ImportInbox], lalu menutup diri. Tidak ada izin penyimpanan: yang dibaca hanya berkas yang dipilih
 * pengguna (Storage Access Framework).
 */
class ImportPickerActivity : Activity() {
    @Suppress("DEPRECATION")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState != null) return // pemilih sudah dibuka sebelum activity dibuat ulang
        val pick = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf("text/csv", "text/comma-separated-values", "application/json", "text/plain", "application/vnd.ms-excel"),
            )
        }
        try {
            startActivityForResult(pick, REQUEST)
        } catch (_: Exception) {
            ImportInbox.deliver(ImportText.Result.Fail(ImportText.NO_PICKER))
            finish()
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val uri = data?.data
        if (requestCode != REQUEST || resultCode != RESULT_OK || uri == null) {
            ImportInbox.deliver(null)
            finish()
            return
        }
        val result = try {
            contentResolver.openInputStream(uri)?.use { ImportText.read(it) }
                ?: ImportText.Result.Fail("Berkas tidak bisa dibuka.")
        } catch (e: Exception) {
            ImportText.Result.Fail("Berkas tidak bisa dibaca: ${e.javaClass.simpleName}")
        }
        ImportInbox.deliver(result)
        finish()
    }

    private companion object {
        const val REQUEST = 7005
    }
}
