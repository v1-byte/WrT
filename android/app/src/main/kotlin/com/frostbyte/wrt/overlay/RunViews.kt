package com.frostbyte.wrt.overlay

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.text.TextPaint
import android.view.View
import kotlin.math.max
import kotlin.math.min

/**
 * Stepper "Langkah 3 dari 8": deretan sel kecil, tiap langkah ⏳ → ✅ atau ❌ (⏭ bila dilewati).
 * Menampilkan jendela [WINDOW] sel yang menyertakan langkah berjalan; langkah yang belum dimulai
 * berupa lingkaran kosong bernomor. Hanya gambar: tidak menerima sentuhan.
 */
class StepperView(c: Context, private val textColor: Int, private val dimColor: Int) : View(c) {
    private val d = c.resources.displayMetrics.density
    private fun dp(v: Float) = v * d

    /** Keadaan satu langkah digambar sebagai bentuk: cincin berdenyut, lingkaran centang, silang, garis. */
    private fun drawStepState(canvas: Canvas, st: StepState, cx: Float, cy: Float) {
        val r = dp(8f)
        val w = dp(1.8f)
        when (st) {
            StepState.RUNNING -> {
                statePaint.style = Paint.Style.STROKE; statePaint.strokeWidth = w
                statePaint.color = AiccColors.WARN; statePaint.alpha = (pulse * 255).toInt()
                canvas.drawCircle(cx, cy, r, statePaint)
            }
            StepState.DONE -> {
                fillPaint.color = AiccColors.SAFE
                canvas.drawCircle(cx, cy, r, fillPaint)
                statePaint.style = Paint.Style.STROKE; statePaint.strokeWidth = w
                statePaint.color = 0xFF0B1F12.toInt(); statePaint.alpha = 255
                canvas.drawLine(cx - dp(3.5f), cy, cx - dp(1f), cy + dp(2.8f), statePaint)
                canvas.drawLine(cx - dp(1f), cy + dp(2.8f), cx + dp(3.8f), cy - dp(2.6f), statePaint)
            }
            StepState.FAILED -> {
                fillPaint.color = AiccColors.DANGER
                canvas.drawCircle(cx, cy, r, fillPaint)
                statePaint.style = Paint.Style.STROKE; statePaint.strokeWidth = w
                statePaint.color = 0xFFFFFFFF.toInt(); statePaint.alpha = 255
                canvas.drawLine(cx - dp(3f), cy - dp(3f), cx + dp(3f), cy + dp(3f), statePaint)
                canvas.drawLine(cx + dp(3f), cy - dp(3f), cx - dp(3f), cy + dp(3f), statePaint)
            }
            StepState.SKIPPED -> {
                statePaint.style = Paint.Style.STROKE; statePaint.strokeWidth = w
                statePaint.color = dimColor; statePaint.alpha = 255
                canvas.drawCircle(cx, cy, r, statePaint)
                canvas.drawLine(cx - dp(3.5f), cy, cx + dp(3.5f), cy, statePaint)
            }
        }
        statePaint.alpha = 255
    }

    private var snap: RunSnapshot? = null
    private var pulse = 1f
    private val pulser = ValueAnimator.ofFloat(0.45f, 1f).apply {
        duration = 600
        repeatCount = ValueAnimator.INFINITE
        repeatMode = ValueAnimator.REVERSE
        addUpdateListener { pulse = it.animatedValue as Float; invalidate() }
    }

    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = dp(1.5f) }
    private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = dp(1.5f) }
    private val statePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND }
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    private val num = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER; textSize = dp(10f); typeface = Typeface.DEFAULT_BOLD
    }

    init {
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        minimumHeight = dp(44f).toInt()
    }

    fun update(s: RunSnapshot) {
        snap = s
        contentDescription = s.spoken
        if (s.steps.any { it.state == StepState.RUNNING }) {
            // Hormati "Hapus animasi": penanda langkah berjalan tampil statis, tidak berdenyut.
            if (MotionPref.reduced(context)) { pulser.cancel(); pulse = 1f }
            else if (!pulser.isRunning) pulser.start()
        } else {
            pulser.cancel()
            pulse = 1f
        }
        invalidate()
    }

    override fun onDetachedFromWindow() {
        pulser.cancel()
        super.onDetachedFromWindow()
    }

    override fun onMeasure(wSpec: Int, hSpec: Int) {
        setMeasuredDimension(
            MeasureSpec.getSize(wSpec),
            resolveSize(dp(44f).toInt(), hSpec)
        )
    }

    override fun onDraw(canvas: Canvas) {
        val s = snap ?: return
        if (s.total <= 0) return
        val cells = min(WINDOW, s.total)
        // Jendela mengikuti langkah berjalan: langkah ini di sel ke-4 bila ada ruang di kanan.
        val cur = max(1, s.current)
        val first = (cur - 3).coerceIn(1, max(1, s.total - cells + 1))
        val w = width.toFloat()
        val cw = w / cells
        val cy = dp(15f)
        line.color = dimColor
        line.alpha = 90
        canvas.drawLine(cw / 2f, cy, w - cw / 2f, cy, line)
        for (i in 0 until cells) {
            val n = first + i
            val cx = cw * i + cw / 2f
            when (s.stateOf(n)) {
                StepState.RUNNING, StepState.DONE, StepState.FAILED, StepState.SKIPPED ->
                    drawStepState(canvas, s.stateOf(n)!!, cx, cy)
                null -> {
                    ring.color = dimColor
                    ring.alpha = 160
                    canvas.drawCircle(cx, cy, dp(8f), ring)
                }
            }
            num.color = if (n == s.current) textColor else dimColor
            canvas.drawText(n.toString(), cx, cy + dp(26f), num)
        }
        // Tanda ada langkah lain di kiri/kanan jendela.
        num.color = dimColor
        if (first > 1) canvas.drawText("…", dp(5f), cy + dp(5f), num)
        if (first + cells - 1 < s.total) canvas.drawText("…", w - dp(5f), cy + dp(5f), num)
    }

    private companion object {
        const val WINDOW = 7
    }
}
