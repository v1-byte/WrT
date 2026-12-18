package com.frostbyte.wrt.overlay

/**
 * Titik serah dari [ImportPickerActivity] ke peta EME. Keduanya satu proses, jadi cukup satu pendengar di memori.
 * Hasil yang tiba saat tidak ada pendengar (peta sudah ditutup) dibuang; tidak disimpan di mana pun.
 */
internal object ImportInbox {
    @Volatile
    var listener: ((ImportText.Result?) -> Unit)? = null

    /** Null berarti pengguna membatalkan pemilihan. */
    fun deliver(result: ImportText.Result?) {
        listener?.invoke(result)
    }
}
