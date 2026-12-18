package com.frostbyte.wrt.overlay

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.view.View
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/**
 * Kompas radar EME. Mawar kompas berputar mengikuti arah HP (utara tetap menunjuk utara sungguhan),
 * penanda tetap di atas = arah HP menghadap. Cincin luar diwarnai per sektor 30° menurut kuat sinyal hasil sapuan
 * (makin terang makin kuat), dan jarum cyan menunjuk arah perkiraan sumber sinyal.
 *
 * Menggambar saja; angka dan alasan ada di panel teks ([EmeFinderPanel]).
 */
internal class EmeCompassView(ctx: Context, private val density: Float) : View(ctx) {
    private val cyan = 0xFF22D3EE.toInt()
    private val violet = 0xFF8B5CF6.toInt()
    private var ink = 0xFFF2F4F8.toInt()
    private var dim = 0xFFA3ABB8.toInt()
    private var ring = 0x33FFFFFF

    private var headingDeg = 0.0
    private var targetDeg: Double? = null
    private var shownTarget: Double? = null
    private var bins: DoubleArray? = null
    private var strong = false

    private val p = Paint(Paint.ANTI_ALIAS_FLAG)
    private val oval = RectF()
    private val needle = Path()

    fun setColors(ink: Int, dim: Int, ring: Int) {
        this.ink = ink; this.dim = dim; this.ring = ring
        invalidate()
    }

    /**
     * [heading] arah HP; [target] arah sumber (derajat dari utara) atau null; [binDbm] daya tiap sektor hasil sapuan;
     * [strongConf] true bila keyakinan sedang (jarum penuh), false bila rendah (jarum putus-putus lebih redup).
     */
    fun update(heading: Double?, target: Double?, binDbm: DoubleArray?, strongConf: Boolean) {
        headingDeg = heading ?: headingDeg
        targetDeg = target
        // Jarum dihaluskan supaya tidak melonjak antar-pembaruan.
        shownTarget = when {
            target == null -> null
            shownTarget == null -> target
            else -> EmeDirection.smoothAngle(shownTarget, target, 0.4)
        }
        bins = binDbm
        strong = strongConf
        invalidate()
    }

    override fun onMeasure(w: Int, h: Int) {
        val width = MeasureSpec.getSize(w).takeIf { it > 0 } ?: dp(220)
        setMeasuredDimension(width, min(width, dp(190)))
    }

    private fun dp(v: Int) = (v * density + 0.5f).toInt()

    override fun onDraw(c: Canvas) {
        val cx = width / 2f
        val cy = height / 2f
        val r = min(width, height) / 2f - dp(6)
        val rimW = dp(14).toFloat()

        // Cakram dalam.
        p.style = Paint.Style.FILL
        p.color = 0x14000000 or (cyan and 0x00FFFFFF)
        c.drawCircle(cx, cy, r - rimW, p)

        // Mawar kompas diputar: utara sungguhan ada di -heading dari atas.
        c.save()
        c.rotate((-headingDeg).toFloat(), cx, cy)

        // Sektor kuat sinyal di cincin luar.
        val b = bins
        if (b != null) {
            val filled = b.filter { !it.isNaN() }
            if (filled.isNotEmpty()) {
                val hi = filled.max()
                val lo = filled.min()
                val span = (hi - lo).coerceAtLeast(1.0)
                oval.set(cx - r + rimW / 2, cy - r + rimW / 2, cx + r - rimW / 2, cy + r - rimW / 2)
                p.style = Paint.Style.STROKE
                p.strokeWidth = rimW
                p.strokeCap = Paint.Cap.BUTT
                for (i in b.indices) {
                    if (b[i].isNaN()) continue
                    val t = ((b[i] - lo) / span).toFloat().coerceIn(0f, 1f)
                    p.color = mix(violet, cyan, t, 60 + (t * 195).toInt())
                    // Sektor i berpusat di i*30° dari utara; Canvas menghitung sudut dari jam 3, jadi geser -90.
                    val start = (i * EmeDirection.BIN_DEG - EmeDirection.BIN_DEG / 2 - 90).toFloat()
                    c.drawArc(oval, start + 1f, EmeDirection.BIN_DEG.toFloat() - 2f, false, p)
                }
            }
        } else {
            p.style = Paint.Style.STROKE
            p.strokeWidth = rimW
            p.color = ring
            c.drawCircle(cx, cy, r - rimW / 2, p)
        }

        // Garis tipis cincin dalam dan tanda tiap 30°.
        p.strokeWidth = dp(1).toFloat()
        p.color = ring
        c.drawCircle(cx, cy, r - rimW, p)
        for (i in 0 until 12) {
            val a = Math.toRadians(i * 30.0)
            val len = if (i % 3 == 0) dp(8) else dp(4)
            val r1 = r - rimW
            val r2 = r1 - len
            c.drawLine(
                (cx + r1 * sin(a)).toFloat(), (cy - r1 * cos(a)).toFloat(),
                (cx + r2 * sin(a)).toFloat(), (cy - r2 * cos(a)).toFloat(), p,
            )
        }

        // Huruf arah (U, T, S, B) tegak mengikuti mawar.
        p.style = Paint.Style.FILL
        p.textAlign = Paint.Align.CENTER
        p.textSize = dp(12).toFloat()
        p.typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        val labels = arrayOf("U", "T", "S", "B")
        for (i in 0 until 4) {
            val a = Math.toRadians(i * 90.0)
            val lr = r - rimW - dp(18)
            val x = (cx + lr * sin(a)).toFloat()
            val y = (cy - lr * cos(a)).toFloat()
            p.color = if (i == 0) 0xFFF87171.toInt() else dim
            c.save()
            c.rotate(headingDeg.toFloat(), x, y)
            c.drawText(labels[i], x, y + p.textSize / 3f, p)
            c.restore()
        }

        // Jarum arah sumber.
        val t = shownTarget
        if (t != null) {
            c.save()
            c.rotate(t.toFloat(), cx, cy)
            val len = r - rimW - dp(26)
            val wdt = dp(9).toFloat()
            needle.reset()
            needle.moveTo(cx, cy - len)
            needle.lineTo(cx - wdt, cy)
            needle.lineTo(cx, cy + dp(6))
            needle.lineTo(cx + wdt, cy)
            needle.close()
            p.style = Paint.Style.FILL
            p.color = if (strong) cyan else (cyan and 0x00FFFFFF) or 0xAA000000.toInt()
            c.drawPath(needle, p)
            // Titik sumber di ujung jarum.
            p.color = 0xFFFFFFFF.toInt()
            c.drawCircle(cx, cy - len, dp(4).toFloat(), p)
            c.restore()
        }
        c.restore()

        // Penanda tetap di atas: arah HP menghadap.
        p.style = Paint.Style.FILL
        p.color = ink
        val tri = Path().apply {
            moveTo(cx, cy - r - dp(1))
            lineTo(cx - dp(6), cy - r + dp(9))
            lineTo(cx + dp(6), cy - r + dp(9))
            close()
        }
        c.drawPath(tri, p)

        // Tengah: titik pusat dan teks.
        p.color = 0xFF07151B.toInt()
        c.drawCircle(cx, cy, dp(15).toFloat(), p)
        p.style = Paint.Style.STROKE
        p.strokeWidth = dp(2).toFloat()
        p.color = cyan
        c.drawCircle(cx, cy, dp(15).toFloat(), p)
        p.style = Paint.Style.FILL
        p.color = cyan
        c.drawCircle(cx, cy, dp(4).toFloat(), p)
    }

    private fun mix(a: Int, b: Int, t: Float, alpha: Int): Int {
        fun ch(sh: Int) = (((a shr sh) and 0xFF) + ((((b shr sh) and 0xFF) - ((a shr sh) and 0xFF)) * t)).toInt()
        return (alpha.coerceIn(0, 255) shl 24) or (ch(16) shl 16) or (ch(8) shl 8) or ch(0)
    }
}
