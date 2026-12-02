package com.frostbyte.identityshield.browser

/** Penghubung sederhana antara overlay dan browser agar halaman dimuat ulang saat identitas diacak. */
object BrowserBridge {
    @Volatile var reload: (() -> Unit)? = null
}
