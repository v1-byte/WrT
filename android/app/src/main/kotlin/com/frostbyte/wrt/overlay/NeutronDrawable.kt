package com.frostbyte.wrt.overlay

import android.animation.ValueAnimator
import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.drawable.Drawable
import android.os.SystemClock
import android.view.animation.LinearInterpolator
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/**
 * Hitungan murni animasi atom/neutron (tanpa Canvas) supaya bisa diuji: posisi elektron di orbit miring,
 * partikel melayang yang membungkus di tepi, dan pengacak deterministik (tanpa Random, jadi gambar stabil).
 */
internal object NeutronMath {
    const val ORBITS = 3
    const val AMBIENT = 16
    const val NUCLEONS = 7

    /** Angka 0..1 yang selalu sama untuk pasangan ([i], [k]). */
    fun hash(i: Int, k: Int): Float {
        var x = i * 374761393 + k * 668265263
        x = (x xor (x ushr 13)) * 1274126177.toInt()
        x = x xor (x ushr 16)
        return (x and 0xFFFF) / 65535f
    }

    fun frac(v: Float): Float = v - kotlin.math.floor(v)

    /** Titik elektron pada elips ([rx], [ry]) yang dimiringkan [tiltDeg], relatif terhadap pusat. Hasil: x, y. */
    fun orbitPoint(angle: Float, rx: Float, ry: Float, tiltDeg: Float): FloatArray {
        val ex = rx * cos(angle)
        val ey = ry * sin(angle)
        val t = Math.toRadians(tiltDeg.toDouble())
        val c = cos(t).toFloat()
        val s = sin(t).toFloat()
        return floatArrayOf(ex * c - ey * s, ex * s + ey * c)
    }

    /** Sudut elektron ke-[n] di orbit [orbit] pada detik [t]; tiap orbit punya periode dan arah sendiri. */
    fun electronAngle(orbit: Int, n: Int, t: Float): Float {
        val period = 5.5f + orbit * 2.2f                 // 5,5 / 7,7 / 9,9 detik
        val dir = if (orbit % 2 == 0) 1f else -1f
        return dir * (2f * PI.toFloat()) * (t / period) + n * PI.toFloat() + orbit * 1.3f
    }

    fun tilt(orbit: Int, t: Float): Float = orbit * 60f + t * 4f

    /** Posisi partikel melayang ke-[i] (0..[w], 0..[h]); membungkus di tepi. Hasil: x, y. */
    fun ambient(i: Int, t: Float, w: Float, h: Float): FloatArray {
        val vx = (hash(i, 3) - 0.5f) * 0.05f           // fraksi lebar per detik
        val vy = (hash(i, 4) - 0.5f) * 0.05f
        return floatArrayOf(frac(hash(i, 1) + vx * t) * w, frac(hash(i, 2) + vy * t) * h)
    }

    /** Getaran halus nukleon ke-[i]: offset dalam satuan jari-jari. Hasil: dx, dy. */
    fun nucleonJitter(i: Int, t: Float): FloatArray =
        floatArrayOf(0.12f * sin(t * 1.7f + i * 2.1f), 0.12f * cos(t * 1.3f + i * 1.7f))
}

/**
 * Latar animasi atom: inti (proton oranye, neutron abu-biru) yang bergetar, tiga orbit miring dengan elektron
 * berekor, dan partikel kecil yang melayang. Sengaja transparan dan redup supaya teks di atasnya tetap terbaca.
 *
 * Berjalan hanya selama tampak ([setVisible]) dan dibatasi ±30 fps. Bila [animate] false (setelan "Hapus animasi"
 * Android) gambarnya diam. Warna mengikuti [OverlayTheme.EnginePalette].
 */
internal class NeutronDrawable(
    private val density: Float,
    private val pal: OverlayTheme.EnginePalette,
    private var profile: ParticleMode.Profile,
) : Drawable() {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val oval = RectF()
    private val t0 = SystemClock.uptimeMillis()
    private var animator: ValueAnimator? = null
    private var lastFrame = 0L
    private var shown = false
    private var glow: RadialGradient? = null
    private var glowW = 0
    private var glowH = 0

    /** Terang butuh alfa sedikit lebih rendah agar titik tidak "kotor" di atas krem. */
    private val gain = if (pal.dark) 1f else 0.8f
    private val accent = pal.orange
    private val cool = pal.muted

    private fun dp(v: Float) = v * density
    private fun withAlpha(c: Int, a: Float): Int =
        (c and 0x00FFFFFF) or ((255 * (a * gain).coerceIn(0f, 1f)).toInt() shl 24)

    /** Ganti profil (mode partikel, penghemat baterai, "Hapus animasi") tanpa membangun ulang tampilan. */
    fun configure(p: ParticleMode.Profile) {
        if (p == profile) return
        profile = p
        if (profile.draw && profile.animated && shown) { stop(); start() } else stop()
        invalidateSelf()
    }

    fun start() {
        if (!profile.draw || !profile.animated || animator?.isRunning == true) return
        animator = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = 1000
            repeatCount = ValueAnimator.INFINITE
            interpolator = LinearInterpolator()
            addUpdateListener {
                val now = SystemClock.uptimeMillis()
                if (now - lastFrame >= profile.frameMs) { lastFrame = now; invalidateSelf() }
            }
            start()
        }
    }

    fun stop() {
        animator?.cancel()
        animator = null
    }

    override fun setVisible(visible: Boolean, restart: Boolean): Boolean {
        val changed = super.setVisible(visible, restart)
        shown = visible
        if (visible) start() else stop()
        return changed
    }

    override fun draw(canvas: Canvas) {
        val b = bounds
        val w = b.width().toFloat()
        val h = b.height().toFloat()
        if (w <= 0f || h <= 0f || !profile.draw) return
        val t = if (profile.animated) (SystemClock.uptimeMillis() - t0) / 1000f else 2f
        val save = canvas.save()
        canvas.clipRect(b)
        canvas.translate(b.left.toFloat(), b.top.toFloat())
        val cx = w / 2f
        val cy = h / 2f

        // Partikel melayang (berkelip pelan).
        paint.style = Paint.Style.FILL
        for (i in 0 until profile.ambient) {
            val p = NeutronMath.ambient(i, t, w, h)
            val tw = 0.5f + 0.5f * sin(t * (0.8f + NeutronMath.hash(i, 5)) + i)
            paint.color = withAlpha(if (i % 3 == 0) accent else cool, 0.06f + 0.14f * tw)
            canvas.drawCircle(p[0], p[1], dp(1.1f + NeutronMath.hash(i, 6) * 1.1f), paint)
        }

        // Cahaya inti.
        if (glow == null || glowW != b.width() || glowH != b.height()) {
            val r = dp(46f)
            glow = RadialGradient(cx, cy, r, withAlpha(accent, 0.16f), withAlpha(accent, 0f), Shader.TileMode.CLAMP)
            glowW = b.width(); glowH = b.height()
        }
        paint.shader = glow
        canvas.drawCircle(cx, cy, dp(46f), paint)
        paint.shader = null

        // Orbit dan elektron berekor.
        val rx = minOf(w, h) * 0.42f
        val ry = rx * 0.38f
        for (o in 0 until profile.orbits) {
            val tilt = NeutronMath.tilt(o, t)
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = dp(0.8f)
            paint.color = withAlpha(cool, 0.10f)
            val s = canvas.save()
            canvas.rotate(tilt, cx, cy)
            oval.set(cx - rx, cy - ry, cx + rx, cy + ry)
            canvas.drawOval(oval, paint)
            canvas.restoreToCount(s)

            paint.style = Paint.Style.FILL
            for (n in 0 until 2) {
                val a = NeutronMath.electronAngle(o, n, t)
                val dir = if (o % 2 == 0) 1f else -1f
                for (k in 0 until 6) {                         // k = 0 kepala, sisanya ekor yang memudar
                    val p = NeutronMath.orbitPoint(a - dir * k * 0.11f, rx, ry, tilt)
                    paint.color = withAlpha(accent, 0.34f * (1f - k / 6f))
                    canvas.drawCircle(cx + p[0], cy + p[1], dp(2.2f - k * 0.25f), paint)
                }
            }
        }

        // Inti: nukleon bergetar; selang-seling proton (oranye) dan neutron (abu-biru).
        val nr = dp(4.2f)
        for (i in 0 until NeutronMath.NUCLEONS) {
            val ang = i * (2f * PI.toFloat() / 6f)
            val base = if (i == 0) floatArrayOf(0f, 0f) else floatArrayOf(cos(ang), sin(ang))
            val j = NeutronMath.nucleonJitter(i, t)
            val px = cx + (base[0] * 0.95f + j[0]) * nr
            val py = cy + (base[1] * 0.95f + j[1]) * nr
            paint.color = withAlpha(if (i % 2 == 0) accent else cool, 0.34f)
            canvas.drawCircle(px, py, nr * 0.9f, paint)
        }
        canvas.restoreToCount(save)
    }

    override fun setAlpha(alpha: Int) {}
    override fun setColorFilter(colorFilter: ColorFilter?) {}
    @Deprecated("Deprecated in Java")
    override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
}
