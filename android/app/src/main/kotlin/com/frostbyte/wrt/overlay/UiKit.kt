package com.frostbyte.wrt.overlay

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.os.Build
import android.view.HapticFeedbackConstants
import android.view.View
import android.widget.ImageView

/** Radius sudut tunggal untuk tombol, kartu, dan kotak tepi. */
internal const val CONTROL_RADIUS_DP = 14

/** Ripple saat ditekan (API 23+). */
internal fun View.ripple(color: Int) {
    if (Build.VERSION.SDK_INT < 23) return
    val mask = GradientDrawable().apply {
        cornerRadius = CONTROL_RADIUS_DP * resources.displayMetrics.density
        setColor(-1)
    }
    foreground = RippleDrawable(ColorStateList.valueOf(color), null, mask)
}

/** Klik dengan getar ringan (mengikuti setelan getar sentuh Android). */
internal fun View.tap(action: () -> Unit) = setOnClickListener {
    performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
    action()
}

/** Kotak tepi dengan titik status di pojok kanan atas. */
internal class EdgeTabView(ctx: Context) : ImageView(ctx) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private var dot = 0
    private var ring = 0

    fun setDot(color: Int, ringColor: Int) {
        if (color == dot && ringColor == ring) return
        dot = color
        ring = ringColor
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        if (dot == 0) return
        val d = resources.displayMetrics.density
        paint.color = ring
        canvas.drawCircle(width - 8 * d, 8 * d, 5.5f * d, paint)
        paint.color = dot
        canvas.drawCircle(width - 8 * d, 8 * d, 4 * d, paint)
    }
}
