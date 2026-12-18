package com.frostbyte.wrt.overlay

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.view.View
import android.view.ViewGroup
import android.view.animation.LinearInterpolator
import android.widget.ImageView
import android.widget.LinearLayout
import com.frostbyte.wrt.R
import kotlin.math.min

/**
 * Kepala robot Kopilot dari sprite 4x4 (aicc_copilot_sheet, hasil kompresi GIF asli).
 * Diam di frame pertama, atau beranimasi dengan durasi frame yang sama seperti GIF bila [animated].
 */
class MascotView(ctx: Context, private val animated: Boolean = false) : View(ctx) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG)
    private val src = Rect()
    private val dst = RectF()
    private var frame = 0
    private var anim: ValueAnimator? = null

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        if (!animated) return
        val total = DockIconView.SPRITE_TOTAL_MS.toInt()
        anim = ValueAnimator.ofInt(0, total - 1).apply {
            duration = total.toLong()
            repeatCount = ValueAnimator.INFINITE
            interpolator = LinearInterpolator()
            addUpdateListener {
                val f = frameAt(it.animatedValue as Int)
                if (f != frame) { frame = f; invalidate() }
            }
            start()
        }
    }

    override fun onDetachedFromWindow() {
        anim?.cancel()
        anim = null
        super.onDetachedFromWindow()
    }

    private fun frameAt(ms: Int): Int {
        var t = ms
        val d = DockIconView.SPRITE_FRAME_MS
        for (i in d.indices) {
            if (t < d[i]) return i
            t -= d[i]
        }
        return 0
    }

    override fun onDraw(canvas: Canvas) {
        val sheet = DockIconView.loadSheet(context) ?: return
        val fw = sheet.width / 4
        val fh = sheet.height / 4
        val col = frame % 4
        val row = frame / 4
        src.set(col * fw, row * fh, col * fw + fw, row * fh + fh)
        val s = min(width.toFloat() / fw, height.toFloat() / fh)
        val dw = fw * s
        val dh = fh * s
        dst.set((width - dw) / 2f, (height - dh) / 2f, (width + dw) / 2f, (height + dh) / 2f)
        canvas.drawBitmap(sheet, src, dst, paint)
    }
}

/** Logo "AiC-C" (aset aicc_logo) setinggi [heightDp], lebar mengikuti rasio gambar. */
fun aiccLogoView(ctx: Context, heightDp: Int): ImageView {
    val d = ctx.resources.displayMetrics.density
    return ImageView(ctx).apply {
        setImageResource(R.drawable.aicc_logo)
        adjustViewBounds = true
        scaleType = ImageView.ScaleType.FIT_START
        contentDescription = "AiC-C"
        layoutParams = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT, (heightDp * d).toInt()
        )
    }
}

/**
 * Logo EME (Signal Finder System) setinggi [heightDp]. Logo berwarna putih dengan aksen cyan, jadi selalu
 * diletakkan di atas lencana gelap (#07151B) supaya tetap terbaca di tema terang maupun gelap.
 */
fun emeLogoView(ctx: Context, heightDp: Int, cornerDp: Int = 10, padDp: Int = 4): ImageView {
    val d = ctx.resources.displayMetrics.density
    return ImageView(ctx).apply {
        setImageResource(R.drawable.eme_logo)
        adjustViewBounds = true
        scaleType = ImageView.ScaleType.FIT_CENTER
        contentDescription = "EME, Signal Finder System"
        val pad = (padDp * d).toInt()
        setPadding(pad, pad, pad, pad)
        background = android.graphics.drawable.GradientDrawable().apply {
            cornerRadius = cornerDp * d
            setColor(0xFF07151B.toInt())
            setStroke((1 * d).toInt(), 0x3322D3EE)
        }
        layoutParams = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT, (heightDp * d).toInt()
        )
    }
}
