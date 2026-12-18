package com.frostbyte.wrt.overlay

import android.content.Context
import android.os.Build
import android.util.DisplayMetrics
import android.view.WindowInsets
import android.view.WindowManager

/**
 * Ukuran area layar yang benar-benar bisa dipakai jendela overlay
 * (di luar status bar dan bilah navigasi). Dihitung ulang setiap dipanggil
 * supaya ikut berubah saat layar diputar.
 */
object ScreenMetrics {

    /** Lebar x tinggi area pakai, dalam piksel. */
    fun usable(ctx: Context, wm: WindowManager): Pair<Int, Int> {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val m = wm.currentWindowMetrics
                val ins = m.windowInsets.getInsetsIgnoringVisibility(
                    WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()
                )
                val w = m.bounds.width() - ins.left - ins.right
                val h = m.bounds.height() - ins.top - ins.bottom
                w to h
            } else {
                val dm = DisplayMetrics()
                @Suppress("DEPRECATION")
                wm.defaultDisplay.getMetrics(dm)
                val id = ctx.resources.getIdentifier("status_bar_height", "dimen", "android")
                val sb = if (id > 0) ctx.resources.getDimensionPixelSize(id) else 0
                dm.widthPixels to (dm.heightPixels - sb)
            }
        } catch (_: Exception) {
            val dm = ctx.resources.displayMetrics
            dm.widthPixels to dm.heightPixels
        }
    }

    fun isLandscape(ctx: Context, wm: WindowManager): Boolean {
        val (w, h) = usable(ctx, wm)
        return w > h
    }
}
