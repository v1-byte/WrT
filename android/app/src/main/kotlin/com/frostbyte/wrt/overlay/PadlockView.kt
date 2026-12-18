package com.frostbyte.wrt.overlay

import android.animation.ArgbEvaluator
import android.animation.ObjectAnimator
import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.view.View
import android.view.animation.DecelerateInterpolator
import android.view.animation.LinearInterpolator
import kotlin.math.min
import kotlin.math.sin

/**
 * Gembok AICC bergaya logam gelap berbingkai neon oranye (senada logo AiC-C).
 * [setOpen] mengangkat gagang dan mengubah cahaya jadi hijau; [shake] menggetarkan gembok
 * dan menyalakan cahaya merah sesaat (PIN salah). Cahaya berdenyut pelan saat terkunci.
 */
class PadlockView(ctx: Context) : View(ctx) {
    private var lift = 0f   // 0 = tertutup, 1 = terbuka
    private var alarm = 0f  // 1 = flash merah, memudar ke 0
    private var pulse = 0f  // fase denyut cahaya
    private var anim: ValueAnimator? = null
    private var alarmAnim: ValueAnimator? = null
    private var pulser: ValueAnimator? = null
    private val d = ctx.resources.displayMetrics.density
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val rect = RectF()
    private val argb = ArgbEvaluator()

    private val orange = AiccColors.NEON
    private val green = AiccColors.SAFE
    private val red = AiccColors.DANGER

    init {
        // setShadowLayer pada bentuk butuh software layer.
        setLayerType(LAYER_TYPE_SOFTWARE, null)
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        pulser = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = 2200
            repeatCount = ValueAnimator.INFINITE
            interpolator = LinearInterpolator()
            addUpdateListener { pulse = it.animatedValue as Float; invalidate() }
            start()
        }
    }

    override fun onDetachedFromWindow() {
        pulser?.cancel(); pulser = null
        anim?.cancel(); alarmAnim?.cancel()
        super.onDetachedFromWindow()
    }

    fun setOpen(open: Boolean) {
        val target = if (open) 1f else 0f
        anim?.cancel()
        anim = ValueAnimator.ofFloat(lift, target).apply {
            duration = 420
            interpolator = DecelerateInterpolator()
            addUpdateListener { lift = it.animatedValue as Float; invalidate() }
            start()
        }
    }

    fun shake() {
        ObjectAnimator.ofFloat(
            this, View.TRANSLATION_X,
            0f, -14 * d, 14 * d, -10 * d, 10 * d, -5 * d, 5 * d, 0f
        ).apply { duration = 420; start() }
        alarmAnim?.cancel()
        alarmAnim = ValueAnimator.ofFloat(1f, 0f).apply {
            duration = 700
            addUpdateListener { alarm = it.animatedValue as Float; invalidate() }
            start()
        }
    }

    /** Warna cahaya: oranye (terkunci), hijau (terbuka), merah (salah). */
    private fun glowColor(): Int {
        val base = argb.evaluate(lift, orange, green) as Int
        return argb.evaluate(alarm, base, red) as Int
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val s = min(width, height).toFloat()
        if (s <= 0f) return
        val glow = glowColor()
        val breathe = 0.75f + 0.25f * sin(pulse * 2f * Math.PI.toFloat())
        val glowR = s * 0.07f * breathe + s * 0.05f * alarm

        // ---- Gagang: pipa logam dengan tepi neon ----
        val top = s * (0.13f - 0.09f * lift)
        val left = s * 0.29f
        val right = s * 0.71f
        val bodyTop = s * 0.46f
        paint.style = Paint.Style.STROKE
        paint.strokeCap = Paint.Cap.ROUND
        paint.shader = null

        fun shackle(width: Float) {
            paint.strokeWidth = width
            rect.set(left, top, right, top + (right - left))
            canvas.drawArc(rect, 180f, 180f, false, paint)
            canvas.drawLine(left, rect.centerY(), left, bodyTop + s * 0.04f, paint)
            // Saat terbuka kaki kanan terangkat lebih pendek, seperti gembok sungguhan.
            canvas.drawLine(right, rect.centerY(), right, bodyTop + s * 0.04f - lift * s * 0.07f, paint)
        }
        paint.color = glow
        paint.setShadowLayer(glowR, 0f, 0f, glow)
        shackle(s * 0.125f)
        paint.clearShadowLayer()
        paint.shader = LinearGradient(
            left, top, right, bodyTop,
            intArrayOf(0xFFF2F2F2.toInt(), 0xFF9A9A9A.toInt(), 0xFF3A3A3A.toInt()), null, Shader.TileMode.CLAMP
        )
        shackle(s * 0.08f)
        paint.shader = null

        // ---- Badan: logam hitam mengilap dengan garis neon ----
        val bl = s * 0.13f
        val br = s * 0.87f
        val bb = s * 0.93f
        rect.set(bl, bodyTop, br, bb)
        val r = s * 0.12f
        paint.style = Paint.Style.FILL
        paint.shader = LinearGradient(
            0f, bodyTop, 0f, bb,
            intArrayOf(0xFF4A4A4A.toInt(), 0xFF181818.toInt(), 0xFF070707.toInt()), null, Shader.TileMode.CLAMP
        )
        canvas.drawRoundRect(rect, r, r, paint)
        paint.shader = null

        paint.style = Paint.Style.STROKE
        paint.strokeWidth = s * 0.03f
        paint.color = glow
        paint.setShadowLayer(glowR, 0f, 0f, glow)
        canvas.drawRoundRect(rect, r, r, paint)
        paint.clearShadowLayer()

        // Kilau kaca di separuh atas badan.
        paint.style = Paint.Style.FILL
        paint.color = 0x24FFFFFF
        rect.set(bl + s * 0.05f, bodyTop + s * 0.04f, br - s * 0.05f, bodyTop + (bb - bodyTop) * 0.46f)
        canvas.drawRoundRect(rect, r * 0.7f, r * 0.7f, paint)

        // Kilau logam menyapu pelan di badan gembok (hanya saat terkunci).
        if (lift < 0.5f) {
            val sx = bl + (br - bl) * ((pulse * 1.6f) % 1f)
            paint.shader = LinearGradient(
                sx - s * 0.12f, bodyTop, sx + s * 0.12f, bodyTop,
                intArrayOf(0x00FFFFFF, 0x38FFFFFF, 0x00FFFFFF), null, Shader.TileMode.CLAMP
            )
            rect.set(bl + s * 0.02f, bodyTop + s * 0.02f, br - s * 0.02f, bb - s * 0.02f)
            canvas.drawRoundRect(rect, r * 0.9f, r * 0.9f, paint)
            paint.shader = null
        }

        // Baut kecil di sudut atas badan.
        paint.style = Paint.Style.FILL
        paint.color = 0xFF8A8A8A.toInt()
        canvas.drawCircle(bl + s * 0.09f, bodyTop + s * 0.09f, s * 0.018f, paint)
        canvas.drawCircle(br - s * 0.09f, bodyTop + s * 0.09f, s * 0.018f, paint)

        // ---- Lubang kunci menyala ----
        val kx = s * 0.5f
        val ky = s * 0.64f
        paint.color = glow
        paint.setShadowLayer(glowR * 1.3f, 0f, 0f, glow)
        canvas.drawCircle(kx, ky, s * 0.075f, paint)
        rect.set(kx - s * 0.03f, ky, kx + s * 0.03f, s * 0.82f)
        canvas.drawRoundRect(rect, s * 0.025f, s * 0.025f, paint)
        paint.clearShadowLayer()
        // Titik terang di tengah lubang.
        paint.color = 0xCCFFFFFF.toInt()
        canvas.drawCircle(kx - s * 0.012f, ky - s * 0.012f, s * 0.022f, paint)
    }
}
