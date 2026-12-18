package com.frostbyte.wrt.overlay

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.SweepGradient
import android.view.View
import android.view.animation.LinearInterpolator
import com.frostbyte.wrt.R
import kotlin.math.min
import kotlin.math.sin

/**
 * Ikon AICC: logo "AiC-C" (aset aicc_logo) di dalam bingkai tipis. Saat [spinning] = true
 * (AICC aktif) logo menyala penuh dan bingkai oranye berputar di sekelilingnya; saat mati
 * logo meredup. Bentuknya lebar, jadi beri tampilan ini rasio sekitar 3:1.
 */
class AiccIconView(ctx: Context) : View(ctx) {
    var spinning: Boolean = false
        set(value) {
            if (field == value) return
            field = value
            if (value) startSpin() else stopSpin()
            invalidate()
        }

    /** AiCC Pro aktif: lencana emas "PRO" di pojok kanan atas ikon. */
    var pro: Boolean = false
        set(value) {
            if (field == value) return
            field = value
            invalidate()
        }

    private val badge = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    private val badgeText = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = 0xFF1A1206.toInt()
        textAlign = Paint.Align.CENTER
        isFakeBoldText = true
    }

    private var angle = 0f
    private var spinner: ValueAnimator? = null
    private val d = ctx.resources.displayMetrics.density
    private val logoPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG)
    private val frame = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val back = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL; color = AiccColors.INK }
    private val rect = RectF()
    private val dst = RectF()
    private val shaderMatrix = Matrix()
    private var sweep: SweepGradient? = null
    private val dim = ColorMatrixColorFilter(ColorMatrix().apply { setSaturation(0.2f) })

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        if (spinning) startSpin()
    }

    override fun onDetachedFromWindow() {
        stopSpin()
        super.onDetachedFromWindow()
    }

    private fun startSpin() {
        if (spinner != null || !isAttachedToWindow) return
        spinner = ValueAnimator.ofFloat(0f, 360f).apply {
            duration = 2400
            repeatCount = ValueAnimator.INFINITE
            interpolator = LinearInterpolator()
            addUpdateListener { angle = it.animatedValue as Float; invalidate() }
            start()
        }
    }

    private fun stopSpin() {
        spinner?.cancel()
        spinner = null
    }

    override fun onSizeChanged(w: Int, h: Int, ow: Int, oh: Int) {
        super.onSizeChanged(w, h, ow, oh)
        sweep = SweepGradient(
            w / 2f, h / 2f,
            intArrayOf(AiccColors.NEON, 0x00FF9800, AiccColors.NEON_DEEP, AiccColors.NEON), null
        )
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val w = width.toFloat()
        val h = height.toFloat()
        if (w <= 0f || h <= 0f) return

        // Latar gelap berpinggiran bulat, sama gaya dengan logo.
        val inset = 1.5f * d
        rect.set(inset, inset, w - inset, h - inset)
        val rad = min(w, h) * 0.28f
        canvas.drawRoundRect(rect, rad, rad, back)

        // Bingkai: redup saat mati, bingkai oranye berputar saat aktif.
        frame.strokeWidth = 1.6f * d
        if (spinning && sweep != null) {
            shaderMatrix.setRotate(angle, w / 2f, h / 2f)
            sweep!!.setLocalMatrix(shaderMatrix)
            frame.shader = sweep
            frame.strokeWidth = 2.2f * d
            frame.alpha = 255
        } else {
            frame.shader = null
            frame.color = 0x55FF9800
        }
        canvas.drawRoundRect(rect, rad, rad, frame)

        // Logo, dipas ke tengah dengan rasio asli.
        val logo = loadLogo(context) ?: return
        val pad = 6f * d
        val boxW = w - pad * 2
        val boxH = h - pad * 2
        val scale = min(boxW / logo.width, boxH / logo.height)
        val lw = logo.width * scale
        val lh = logo.height * scale
        dst.set((w - lw) / 2f, (h - lh) / 2f, (w + lw) / 2f, (h + lh) / 2f)
        if (spinning) {
            // Berdenyut lembut menandakan AICC hidup.
            logoPaint.colorFilter = null
            logoPaint.alpha = (235 + 20 * sin(Math.toRadians(angle.toDouble() * 2))).toInt().coerceIn(0, 255)
        } else {
            logoPaint.colorFilter = dim
            logoPaint.alpha = 170
        }
        canvas.drawBitmap(logo, null, dst, logoPaint)

        if (pro) {
            val bw = 26f * d
            val bh = 13f * d
            val bx = w - bw / 2f - 2f * d
            val by = bh / 2f + 1f * d
            rect.set(bx - bw / 2f, by - bh / 2f, bx + bw / 2f, by + bh / 2f)
            badge.shader = android.graphics.LinearGradient(
                0f, rect.top, 0f, rect.bottom,
                intArrayOf(0xFFFFE082.toInt(), AiccColors.GOLD, AiccColors.NEON_DEEP), null,
                android.graphics.Shader.TileMode.CLAMP
            )
            canvas.drawRoundRect(rect, bh / 2f, bh / 2f, badge)
            badgeText.textSize = 8.5f * d
            canvas.drawText("PRO", bx, by + 3f * d, badgeText)
        }
    }

    companion object {
        @Volatile private var logoCache: Bitmap? = null

        private fun loadLogo(ctx: Context): Bitmap? {
            logoCache?.let { return it }
            return try {
                BitmapFactory.decodeResource(ctx.resources, R.drawable.aicc_logo).also { logoCache = it }
            } catch (_: Throwable) {
                null
            }
        }
    }
}
