package com.frostbyte.wrt.overlay

import android.content.Context
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal

/**
 * Verifikasi sidik jari / wajah / kunci layar untuk langkah AICC yang berisiko.
 * Memakai BiometricPrompt bawaan sistem (API 30+). Di perangkat yang tidak mendukung,
 * [available] false dan persetujuan biasa (ketuk Izinkan) yang berlaku.
 */
object AiBiometric {
    private const val AUTH = BiometricManager.Authenticators.BIOMETRIC_STRONG or
        BiometricManager.Authenticators.DEVICE_CREDENTIAL

    fun available(ctx: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        return try {
            val bm = ctx.getSystemService(BiometricManager::class.java)
            bm != null && bm.canAuthenticate(AUTH) == BiometricManager.BIOMETRIC_SUCCESS
        } catch (_: Exception) {
            false
        }
    }

    /** [done] dipanggil di thread utama: true bila lolos, false bila gagal/dibatalkan/tidak bisa tampil. */
    fun authenticate(ctx: Context, title: String, subtitle: String, done: (Boolean) -> Unit) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) { done(false); return }
        try {
            val prompt = BiometricPrompt.Builder(ctx)
                .setTitle(title)
                .setSubtitle(subtitle)
                .setAllowedAuthenticators(AUTH)
                .build()
            prompt.authenticate(
                CancellationSignal(),
                ctx.mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) = done(true)
                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) = done(false)
                }
            )
        } catch (_: Exception) {
            // Gagal tertutup: langkah berisiko tidak dijalankan bila verifikasi tidak bisa ditampilkan.
            done(false)
        }
    }
}
