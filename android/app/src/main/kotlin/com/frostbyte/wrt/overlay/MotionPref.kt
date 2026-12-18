package com.frostbyte.wrt.overlay

import android.content.Context
import android.provider.Settings

/**
 * Setelan "Hapus animasi" Android (Aksesibilitas, Pengaturan pengembang) menjadikan skala durasi animator 0.
 * AICC menghormatinya: bingkai tidak berputar, sorotan statis tanpa kedip, penunjuk langsung pindah,
 * stepper tidak berdenyut, dan panel muncul/hilang tanpa meluncur.
 *
 * Catatan penting: dengan skala 0, ValueAnimator langsung selesai begitu dimulai. Pewaktu yang bergantung
 * pada animator (mis. batas waktu kartu persetujuan) harus memakai Handler pada mode ini.
 */
object MotionPref {
    /** Murni, untuk diuji: skala animator 0 (atau negatif/tak valid) berarti animasi dimatikan. */
    internal fun isReducedScale(scale: Float): Boolean = scale <= 0f

    fun reduced(ctx: Context): Boolean = try {
        isReducedScale(Settings.Global.getFloat(ctx.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f))
    } catch (_: Exception) {
        false
    }
}
