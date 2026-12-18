package com.frostbyte.wrt.overlay

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Rect
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.SweepGradient
import android.view.View
import android.view.animation.LinearInterpolator
import com.frostbyte.wrt.R
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/**
 * Ikon tombol melayang yang digambar sendiri (vektor) dan beranimasi:
 *  AI    : kilau bintang berdenyut + cincin gradien berputar saat aktif
 *  SEND  : pesawat kertas
 *  CLOSE : tanda silang
 *  TRASH : hapus percakapan
 * Animasi otomatis ikut pengaturan "skala durasi animasi" Android (0 = mati).
 */
class DockIconView(ctx: Context, private val kind: Kind) : View(ctx) {

    enum class Kind { AI, SEND, CLOSE, TRASH, STOP }

    var accent: Int = 0xFF7C4DFF.toInt()
        set(v) { field = v; invalidate() }

    var active: Boolean = false
        set(v) {
            if (field == v) return
            field = v
            syncAnimator()
            popOnce()
            invalidate()
        }

    /** Kemajuan tugas agen (0..1) untuk tombol STOP: cincin jingga di dalam cincin merah. */
    var progress: Float = 0f
        set(v) {
            val nv = v.coerceIn(0f, 1f)
            if (field == nv) return
            field = nv
            invalidate()
        }

    private var phase = 0f
    private val density = ctx.resources.displayMetrics.density

    private val anim = ValueAnimator.ofFloat(0f, 1f).apply {
        duration = if (kind == Kind.AI) SPRITE_TOTAL_MS else 2600L
        repeatCount = ValueAnimator.INFINITE
        interpolator = LinearInterpolator()
        addUpdateListener { phase = it.animatedValue as Float; invalidate() }
    }

    private val bg = Paint(Paint.ANTI_ALIAS_FLAG)
    private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val path = Path()
    private val rect = RectF()

    init {
        // setShadowLayer pada bentuk butuh software layer di Android lama.
        setLayerType(LAYER_TYPE_SOFTWARE, null)
        isClickable = true
        isFocusable = true
    }

    private fun syncAnimator() {
        val animated = (active && kind == Kind.AI) || kind == Kind.STOP
        if (animated && isAttachedToWindow) {
            if (!anim.isStarted) anim.start()
        } else {
            anim.cancel()
            phase = 0f
        }
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        syncAnimator()
    }

    override fun onDetachedFromWindow() {
        anim.cancel()
        super.onDetachedFromWindow()
    }

    /** Efek tekan: mengecil sedikit lalu memantul kembali. Dipanggil dari pendengar sentuh dock. */
    fun setPress(down: Boolean) {
        animate().cancel()
        if (down) {
            animate().scaleX(0.86f).scaleY(0.86f).setDuration(90).start()
        } else {
            animate().scaleX(1f).scaleY(1f).setDuration(220)
                .setInterpolator(android.view.animation.OvershootInterpolator(3f)).start()
        }
    }

    /** Hentakan kecil saat status berubah (ON/OFF). */
    private fun popOnce() {
        if (!isAttachedToWindow) return
        animate().cancel()
        scaleX = 0.8f; scaleY = 0.8f
        animate().scaleX(1f).scaleY(1f).setDuration(320)
            .setInterpolator(android.view.animation.OvershootInterpolator(3.5f)).start()
    }

    override fun onDraw(canvas: Canvas) {
        val w = width.toFloat()
        val h = height.toFloat()
        val cx = w / 2f
        val cy = h / 2f
        val sw = 1.6f * density
        // Sisakan ~7% ruang: efek pantul (skala >1) tidak memotong cincin di tepi tampilan.
        val r = (min(w, h) / 2f - sw) * 0.93f
        val ir = r * 0.52f // jari-jari area glyph

        // Latar cakram gelap bergradien radial
        bg.shader = RadialGradient(
            cx, cy * 0.75f, r * 1.25f,
            intArrayOf(0xFF232B3A.toInt(), 0xFF0A0D13.toInt()), null, Shader.TileMode.CLAMP
        )
        canvas.drawCircle(cx, cy, r, bg)

        // Cincin: berputar bergradien saat aktif, abu-abu tipis saat mati
        ring.strokeWidth = sw
        val tone = tone()
        val stopLook = kind == Kind.STOP || (kind == Kind.SEND && active)
        if (stopLook) {
            // Cincin merah berdenyut: jelas ini tombol berhenti.
            val pulse = if (kind == Kind.STOP) 0.65f + 0.35f * sin(phase * 2f * Math.PI.toFloat()) else 1f
            ring.shader = null
            ring.strokeWidth = sw * 1.6f
            ring.color = ((200 * pulse).toInt() shl 24) or 0x00FF3D3D
            canvas.drawCircle(cx, cy, r, ring)
            if (kind == Kind.STOP && progress > 0f) drawProgress(canvas, cx, cy, r, sw)
        } else if (active && kind != Kind.SEND && kind != Kind.CLOSE && kind != Kind.TRASH) {
            canvas.save()
            canvas.rotate(phase * 360f, cx, cy)
            ring.shader = SweepGradient(
                cx, cy,
                intArrayOf(tone, (tone and 0x00FFFFFF) or 0x10000000, tone), null
            )
            ring.strokeWidth = sw * 1.35f
            canvas.drawCircle(cx, cy, r, ring)
            canvas.restore()
            ring.shader = null
        } else {
            ring.shader = null
            ring.color = 0x66FFFFFF
            canvas.drawCircle(cx, cy, r, ring)
        }

        when (kind) {
            Kind.AI -> drawAi(canvas, cx, cy, ir, tone)
            Kind.SEND -> if (active) drawStop(canvas, cx, cy, ir) else drawSend(canvas, cx, cy, ir)
            Kind.STOP -> drawStop(canvas, cx, cy, ir)
            Kind.CLOSE -> drawClose(canvas, cx, cy, ir)
            Kind.TRASH -> drawTrash(canvas, cx, cy, ir)
        }
    }

    /** Busur kemajuan langkah: jalur redup penuh, busur terang searah jarum jam dari atas. */
    private fun drawProgress(c: Canvas, cx: Float, cy: Float, r: Float, sw: Float) {
        val pr = r * 0.84f
        rect.set(cx - pr, cy - pr, cx + pr, cy + pr)
        ring.shader = null
        ring.strokeCap = Paint.Cap.ROUND
        ring.strokeWidth = sw * 1.5f
        ring.color = 0x33FFFFFF
        c.drawArc(rect, 0f, 360f, false, ring)
        // Mendekati batas langkah: warna beralih dari kuning ke jingga-merah.
        ring.color = if (progress > 0.85f) 0xFFFF6E40.toInt() else 0xFFFFD54F.toInt()
        c.drawArc(rect, -90f, 360f * progress, false, ring)
        ring.strokeCap = Paint.Cap.BUTT
    }

    private fun tone(): Int = when {
        kind == Kind.AI -> if (active) 0xFFFF9800.toInt() else 0xFF8A8F98.toInt()
        else -> 0xFFE8EAF0.toInt()
    }

    private fun star(p: Path, cx: Float, cy: Float, ro: Float, ri: Float) {
        p.reset()
        for (i in 0 until 8) {
            val a = Math.PI / 4.0 * i - Math.PI / 2.0
            val rr = if (i % 2 == 0) ro else ri
            val x = cx + (rr * cos(a)).toFloat()
            val y = cy + (rr * sin(a)).toFloat()
            if (i == 0) p.moveTo(x, y) else p.lineTo(x, y)
        }
        p.close()
    }

    private val spritePaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG)
    private val srcRect = Rect()
    private val dstRect = RectF()
    private val dimFilter = ColorMatrixColorFilter(ColorMatrix().apply { setSaturation(0.15f) })

    private fun frameAt(ms: Float): Int {
        var t = ms.toInt().coerceIn(0, SPRITE_TOTAL_MS.toInt() - 1)
        for (i in SPRITE_FRAME_MS.indices) {
            if (t < SPRITE_FRAME_MS[i]) return i
            t -= SPRITE_FRAME_MS[i]
        }
        return 0
    }

    /** Kepala robot beranimasi (sprite 4x4 dari GIF). Diam dan pudar saat nonaktif. */
    private fun drawAi(c: Canvas, cx: Float, cy: Float, ir: Float, tone: Int) {
        val sheet = loadSheet(context)
        if (sheet == null) { drawAiStar(c, cx, cy, ir, tone); return }
        val fw = sheet.width / 4
        val fh = sheet.height / 4
        val idx = if (active) frameAt(phase * SPRITE_TOTAL_MS) else 0
        srcRect.set((idx % 4) * fw, (idx / 4) * fh, (idx % 4 + 1) * fw, (idx / 4 + 1) * fh)
        val w = ir * 2.75f
        val h = w * fh / fw
        dstRect.set(cx - w / 2f, cy - h / 2f + h * 0.05f, cx + w / 2f, cy + h / 2f + h * 0.05f)
        spritePaint.colorFilter = if (active) null else dimFilter
        spritePaint.alpha = if (active) 255 else 200
        c.drawBitmap(sheet, srcRect, dstRect, spritePaint)
    }

    /**
     * Tombol berhenti bergaya logam: segi delapan hitam berbingkai neon merah (senada logo AiC-C),
     * dengan kotak stop merah mengilap di tengah, kilau kaca, dan cahaya yang berdenyut.
     */
    private fun drawStop(c: Canvas, cx: Float, cy: Float, ir: Float) {
        val pulse = 0.75f + 0.25f * sin(phase * 2f * Math.PI.toFloat())
        val glowR = 9f * density / 3f * pulse

        // Segi delapan logam gelap.
        val R = ir * 1.28f
        path.reset()
        for (i in 0 until 8) {
            val a = Math.PI / 4.0 * i + Math.PI / 8.0
            val x = cx + (R * cos(a)).toFloat()
            val y = cy + (R * sin(a)).toFloat()
            if (i == 0) path.moveTo(x, y) else path.lineTo(x, y)
        }
        path.close()
        fill.shader = LinearGradient(
            cx, cy - R, cx, cy + R,
            intArrayOf(0xFF4A4A4A.toInt(), 0xFF161616.toInt(), 0xFF060606.toInt()), null, Shader.TileMode.CLAMP
        )
        c.drawPath(path, fill)
        fill.shader = null
        line.strokeWidth = 1.6f * density
        line.color = 0xFFFF3D3D.toInt()
        line.setShadowLayer(glowR, 0f, 0f, 0xFFFF3D3D.toInt())
        c.drawPath(path, line)
        line.clearShadowLayer()

        // Kotak stop merah mengilap.
        val half = ir * 0.58f
        rect.set(cx - half, cy - half, cx + half, cy + half)
        fill.shader = LinearGradient(
            cx, cy - half, cx, cy + half,
            intArrayOf(0xFFFF8A80.toInt(), 0xFFFF1744.toInt(), 0xFF8E0000.toInt()), null, Shader.TileMode.CLAMP
        )
        fill.setShadowLayer(glowR * 1.4f, 0f, 0f, 0xFFFF1744.toInt())
        c.drawRoundRect(rect, half * 0.3f, half * 0.3f, fill)
        fill.clearShadowLayer()
        fill.shader = null
        // Tepi terang tipis + kilau kaca di bagian atas.
        line.strokeWidth = 0.9f * density
        line.color = 0x88FFFFFF.toInt()
        c.drawRoundRect(rect, half * 0.3f, half * 0.3f, line)
        fill.color = 0x4DFFFFFF
        rect.set(cx - half * 0.8f, cy - half * 0.88f, cx + half * 0.8f, cy - half * 0.08f)
        c.drawRoundRect(rect, half * 0.24f, half * 0.24f, fill)
    }

    private fun drawAiStar(c: Canvas, cx: Float, cy: Float, ir: Float, tone: Int) {
        val pulse = if (active) 1f + 0.09f * sin(phase * 2f * Math.PI.toFloat() * 2f) else 1f
        val big = ir * 1.05f * pulse
        fill.shader = LinearGradient(
            cx - ir, cy - ir, cx + ir, cy + ir,
            if (active) intArrayOf(0xFFFFFFFF.toInt(), tone, 0xFF26C6DA.toInt())
            else intArrayOf(0xFFB0B4BB.toInt(), 0xFF8A8F98.toInt(), 0xFF6F747C.toInt()),
            null, Shader.TileMode.CLAMP
        )
        if (active) fill.setShadowLayer(8f * density / 3f, 0f, 0f, tone) else fill.clearShadowLayer()
        star(path, cx - ir * 0.18f, cy + ir * 0.12f, big, big * 0.24f)
        c.drawPath(path, fill)
        // Kilau kecil di kanan atas, berkedip berlawanan fase
        val twinkle = if (active) 0.65f + 0.35f * sin(phase * 2f * Math.PI.toFloat() * 2f + 1.7f) else 0.8f
        star(path, cx + ir * 0.72f, cy - ir * 0.72f, ir * 0.42f * twinkle, ir * 0.42f * twinkle * 0.26f)
        c.drawPath(path, fill)
        fill.clearShadowLayer()
        fill.shader = null
    }

    private fun drawSend(c: Canvas, cx: Float, cy: Float, ir: Float) {
        fill.color = 0xFFFFFFFF.toInt()
        path.reset()
        path.moveTo(cx - ir * 0.8f, cy - ir * 0.75f)
        path.lineTo(cx + ir * 0.95f, cy)
        path.lineTo(cx - ir * 0.8f, cy + ir * 0.75f)
        path.lineTo(cx - ir * 0.4f, cy)
        path.close()
        c.drawPath(path, fill)
    }

    private fun drawClose(c: Canvas, cx: Float, cy: Float, ir: Float) {
        line.strokeWidth = 2.2f * density
        line.color = 0xFFE8EAF0.toInt()
        val d = ir * 0.62f
        c.drawLine(cx - d, cy - d, cx + d, cy + d, line)
        c.drawLine(cx + d, cy - d, cx - d, cy + d, line)
    }

    private fun drawTrash(c: Canvas, cx: Float, cy: Float, ir: Float) {
        line.strokeWidth = 1.9f * density
        line.color = 0xFFE8EAF0.toInt()
        val d = ir * 0.6f
        rect.set(cx - d, cy - d * 0.45f, cx + d, cy + d)
        c.drawRoundRect(rect, 2f * density, 2f * density, line)
        c.drawLine(cx - d * 1.2f, cy - d * 0.6f, cx + d * 1.2f, cy - d * 0.6f, line)
        c.drawLine(cx - d * 0.35f, cy - d * 0.95f, cx + d * 0.35f, cy - d * 0.95f, line)
    }

    companion object {
        /** Durasi tiap frame animasi kepala robot (ms), sama dengan GIF aslinya. */
        internal val SPRITE_FRAME_MS = intArrayOf(140, 280, 140, 280, 160, 160, 160, 160, 160, 160, 160, 160, 360, 120, 360, 120)
        internal val SPRITE_TOTAL_MS: Long = SPRITE_FRAME_MS.sum().toLong()

        @Volatile private var sheetCache: Bitmap? = null

        internal fun loadSheet(ctx: Context): Bitmap? {
            sheetCache?.let { return it }
            return try {
                BitmapFactory.decodeResource(ctx.resources, R.drawable.aicc_copilot_sheet)
                    .also { sheetCache = it }
            } catch (_: Throwable) {
                null
            }
        }
    }
}
