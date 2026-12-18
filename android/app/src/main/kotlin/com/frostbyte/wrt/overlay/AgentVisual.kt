package com.frostbyte.wrt.overlay

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.SweepGradient
import android.graphics.Typeface
import android.text.TextPaint
import android.text.TextUtils
import android.view.View
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.view.animation.LinearInterpolator

/**
 * Lapisan layar penuh yang tidak bisa disentuh, tampil selama agen AICC bekerja supaya terlihat
 * seperti ponsel sedang dikendalikan AI: bingkai bercahaya berputar di tepi layar, spanduk
 * "AI mengendalikan HP" berisi langkah yang sedang dikerjakan, serta penunjuk yang meluncur ke
 * elemen yang akan diketuk (dengan efek riak), digeser, atau ke tombol Kembali/Beranda.
 *
 * Sorotan: elemen atau berkas yang sedang dikerjakan dibingkai kotak berkedip berwarna tingkat akses
 * (🟢 hijau, 🟡 kuning, 🔴 merah). Begitu aksinya selesai kotak itu berubah hijau (berhasil) atau merah
 * (gagal) sebentar, lalu memudar. Aksi tanpa elemen di layar (pindai Unduhan, pasang APK, shell) menampilkan
 * kartu berkas berkedip di bawah spanduk.
 *
 * Label dan penanda hasil: di samping kotak tampil label pendek ("Ketuk Wi-Fi"), dan begitu aksi selesai
 * muncul ikon ✓ (berhasil) atau ✕ (gagal) di sudut kotak plus kata "Berhasil"/"Gagal" di label, supaya hasil
 * tidak hanya dibedakan lewat warna hijau/merah (sulit dibaca penyandang buta warna merah-hijau).
 *
 * Lapisan ini hanya gambar: tidak menerima sentuhan dan tidak mengubah apa pun di layar.
 */
/** Aksi yang bekerja pada berkas/data, bukan elemen layar: ditampilkan sebagai kartu berkas berkedip. */
private val FILE_TYPES = setOf(
    "scan_cleanup", "trash_group", "restore_trash", "scan_photos", "delete_photos",
    "install_apk", "shell", "device_status", "list_apps",
)

/**
 * Label sorotan yang singkat dari deskripsi aksi: "Ketuk [4] “Wi-Fi”" jadi "Ketuk Wi-Fi". Nomor elemen dan
 * tanda kutip dibuang, "Isi ... dengan: ..." dipotong sebelum isinya, awalan "Menunggu izin:" dibuang.
 */
internal fun highlightLabel(desc: String, max: Int = 28): String {
    var t = desc.trim().removePrefix("Menunggu izin:").trim()
    t = t.substringBefore(" dengan:")
    t = t.replace(Regex("\\s*\\[\\d+\\]\\s*"), " ")
        .replace("“", "").replace("”", "").replace("\"", "")
        .replace(Regex("\\s+"), " ").trim()
    return if (t.length <= max) t else t.take(max - 1).trimEnd() + "…"
}

class AgentVisual(private val ctx: Context, private val wm: WindowManager) {
    private var view: VisualView? = null

    val isShowing: Boolean get() = view != null

    fun show() {
        if (view != null) return
        val v = VisualView(ctx)
        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        )
        try {
            wm.addView(v, lp)
        } catch (_: Exception) {
            return
        }
        view = v
        v.begin()
    }

    fun hide() {
        val v = view ?: return
        view = null
        v.end()
        try { wm.removeView(v) } catch (_: Exception) {}
    }

    /**
     * Dipanggil di thread utama tepat sebelum agen menjalankan sebuah aksi. [tierColor] mewarnai sorotan
     * sesuai tingkat akses; [total] adalah batas langkah, untuk batang kemajuan di spanduk.
     */
    fun act(type: String, target: Rect?, label: String, step: Int, tierColor: Int = AiccColors.NEON, total: Int = 0) {
        view?.act(type, target, label, step, tierColor, total)
    }

    /** Hasil aksi terakhir (thread utama): sorotan berkedip jadi hijau atau merah, lalu memudar. */
    fun result(ok: Boolean) {
        view?.result(ok)
    }

    private class VisualView(c: Context) : View(c) {
        private val d = c.resources.displayMetrics.density
        private fun dp(v: Float) = v * d

        /** Setelan "Hapus animasi": gambar statis, tanpa putaran, kedip, atau luncuran. */
        private val reduced = MotionPref.reduced(c)
        private val clearRunnable = Runnable { clearHighlight() }
        private var angle = 0f
        private var shader: SweepGradient? = null
        private val shaderMatrix = Matrix()
        private val spin = ValueAnimator.ofFloat(0f, 360f).apply {
            duration = 3600
            repeatCount = ValueAnimator.INFINITE
            interpolator = LinearInterpolator()
            addUpdateListener { angle = it.animatedValue as Float; invalidate() }
        }

        private val border = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
        private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
        private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
        private val title = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFFFFFF.toInt(); typeface = Typeface.DEFAULT_BOLD; textSize = dp(13f)
        }
        private val sub = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFD7BFA8.toInt(); textSize = dp(12f)
        }
        private val tag = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFFFFFF.toInt(); typeface = Typeface.DEFAULT_BOLD; textSize = dp(11f)
        }

        // Banner
        private var bannerText = ""
        private var bannerStep = 0
        private var bannerTotal = 0

        // Sorotan elemen/berkas yang sedang dikerjakan
        private var hl: RectF? = null
        private var hlColor = AiccColors.NEON
        private var hlAlpha = 0f
        private var hlBlink = 1f
        private var fileLabel: String? = null
        private var fileIcon = "📄"
        private var hlLabel = ""
        /** 0 = menunggu hasil, 1 = berhasil (✓), -1 = gagal (✕). */
        private var hlResult = 0
        private val badge = Paint(Paint.ANTI_ALIAS_FLAG)
        private val glyph = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND
        }
        private val glyphPath = Path()
        private var blinkAnim: ValueAnimator? = null
        private var fadeAnim: ValueAnimator? = null
        private val rectPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val chipText = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFFFFFF.toInt(); typeface = Typeface.DEFAULT_BOLD; textSize = dp(12f)
        }

        // Penunjuk
        private var px = 0f
        private var py = 0f
        private var pointerOn = false
        private var ripple = 0f
        private var rippleOn = false
        private var pointerTag = ""
        private var move: ValueAnimator? = null
        private var pulseAnim: ValueAnimator? = null

        init {
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }

        fun begin() { if (!reduced) spin.start() }

        fun end() {
            spin.cancel()
            move?.cancel()
            pulseAnim?.cancel()
            blinkAnim?.cancel()
            fadeAnim?.cancel()
            removeCallbacks(clearRunnable)
        }

        /** Kedip lembut: 0,35 sampai 1 setiap ~0,5 dtk, selama sorotan menunggu hasil. */
        private fun startBlink() {
            fadeAnim?.cancel()
            removeCallbacks(clearRunnable)
            hlAlpha = 1f
            if (reduced) { hlBlink = 1f; invalidate(); return }
            if (blinkAnim?.isRunning == true) return
            blinkAnim = ValueAnimator.ofFloat(0.35f, 1f).apply {
                duration = 520
                repeatCount = ValueAnimator.INFINITE
                repeatMode = ValueAnimator.REVERSE
                addUpdateListener { hlBlink = it.animatedValue as Float; invalidate() }
                start()
            }
        }

        private fun clearHighlight() {
            blinkAnim?.cancel()
            fadeAnim?.cancel()
            removeCallbacks(clearRunnable)
            hl = null
            fileLabel = null
            hlLabel = ""
            hlResult = 0
            hlAlpha = 0f
            hlBlink = 1f
            invalidate()
        }

        /** Aksi selesai: kotak berhenti berkedip, berwarna hijau/merah ~0,8 dtk, lalu memudar. */
        fun result(ok: Boolean) {
            if (hl == null && fileLabel == null) return
            blinkAnim?.cancel()
            hlBlink = 1f
            hlColor = if (ok) AiccColors.SAFE else AiccColors.DANGER
            hlResult = if (ok) 1 else -1
            hlAlpha = 1f
            invalidate()
            fadeAnim?.cancel()
            removeCallbacks(clearRunnable)
            if (reduced) {
                // Tanpa pemudaran: sorotan hasil (✓/✕) bertahan sebentar lalu hilang sekaligus.
                postDelayed(clearRunnable, 1200)
                return
            }
            fadeAnim = ValueAnimator.ofFloat(1f, 0f).apply {
                startDelay = 800
                duration = 400
                addUpdateListener { hlAlpha = it.animatedValue as Float; invalidate() }
                addListener(object : AnimatorListenerAdapter() {
                    private var cancelled = false
                    override fun onAnimationCancel(a: Animator) { cancelled = true }
                    override fun onAnimationEnd(a: Animator) { if (!cancelled) clearHighlight() }
                })
                start()
            }
        }

        private fun fileIconFor(type: String): String = when (type) {
            "trash_group" -> "🗑"
            "restore_trash" -> "♻"
            "scan_cleanup", "scan_photos", "list_apps" -> "🔍"
            "delete_photos" -> "🖼"
            "install_apk" -> "📦"
            "shell" -> "⌨"
            "device_status" -> "📊"
            else -> "📄"
        }

        override fun onSizeChanged(w: Int, h: Int, ow: Int, oh: Int) {
            super.onSizeChanged(w, h, ow, oh)
            shader = SweepGradient(
                w / 2f, h / 2f,
                intArrayOf(0xFF7C4DFF.toInt(), 0xFFFF9800.toInt(), 0xFFE65100.toInt(), 0xFF7C4DFF.toInt()),
                null
            )
        }

        fun act(type: String, rect: Rect?, label: String, step: Int, tierColor: Int, total: Int) {
            bannerText = label
            bannerStep = step
            bannerTotal = total
            hlColor = tierColor
            hlResult = 0
            hlLabel = highlightLabel(label)
            if (rect != null && !rect.isEmpty) {
                // Kotak sedikit lebih besar dari elemen supaya garisnya tidak menutupi isinya.
                val pad = dp(4f)
                hl = RectF(rect.left - pad, rect.top - pad, rect.right + pad, rect.bottom + pad)
                fileLabel = null
                startBlink()
            } else if (type in FILE_TYPES) {
                hl = null
                fileLabel = label
                fileIcon = fileIconFor(type)
                startBlink()
            } else {
                clearHighlight()
            }
            invalidate()
            val w = width.toFloat()
            val h = height.toFloat()
            if (w <= 0f || h <= 0f) return
            if (type == "preview") {
                // Menunggu izin: penunjuk hanya menunjuk target, belum mengetuk.
                if (rect != null && !rect.isEmpty) {
                    pointerTag = "Menunggu izin"
                    goTo(rect.exactCenterX(), rect.exactCenterY()) {}
                }
                return
            }
            if (rect != null && !rect.isEmpty) {
                pointerTag = when (type) {
                    "long_press" -> "Tekan lama"
                    "type" -> "Mengetik"
                    "submit" -> "Enter"
                    else -> "Ketuk"
                }
                goTo(rect.exactCenterX(), rect.exactCenterY()) {
                    pulse(if (type == "long_press") 900L else 600L)
                }
                return
            }
            when (type) {
                "scroll_down" -> swipe(w / 2, h * 0.7f, w / 2, h * 0.3f, "Gulir")
                "scroll_up" -> swipe(w / 2, h * 0.3f, w / 2, h * 0.7f, "Gulir")
                "swipe_left" -> swipe(w * 0.8f, h / 2, w * 0.2f, h / 2, "Geser")
                "swipe_right" -> swipe(w * 0.2f, h / 2, w * 0.8f, h / 2, "Geser")
                "back" -> { pointerTag = "Kembali"; goTo(w * 0.22f, h - dp(26f)) { pulse(500L) } }
                "home" -> { pointerTag = "Beranda"; goTo(w * 0.5f, h - dp(26f)) { pulse(500L) } }
                "notifications", "quick_settings" -> {
                    pointerTag = if (type == "notifications") "Notifikasi" else "Pengaturan cepat"
                    goTo(w * 0.5f, dp(8f)) { glide(w * 0.5f, h * 0.45f, 420L) { pulse(350L) } }
                }
                "recents" -> { pointerTag = "Aplikasi terbaru"; goTo(w * 0.78f, h - dp(26f)) { pulse(500L) } }
            }
        }

        private fun goTo(x: Float, y: Float, then: () -> Unit) {
            if (!pointerOn) {
                // Pertama muncul: meluncur dari bawah target.
                px = x
                py = (y + dp(180f)).coerceAtMost(height.toFloat())
                pointerOn = true
            }
            glide(x, y, 450L, then)
        }

        private fun swipe(x1: Float, y1: Float, x2: Float, y2: Float, label: String) {
            pointerTag = label
            goTo(x1, y1) { glide(x2, y2, 420L) { pulse(350L) } }
        }

        private fun glide(x: Float, y: Float, ms: Long, then: () -> Unit) {
            if (reduced) {
                // Langsung pindah ke tujuan, tanpa meluncur.
                move?.cancel()
                px = x; py = y
                invalidate()
                then()
                return
            }
            val sx = px
            val sy = py
            move?.cancel()
            move = ValueAnimator.ofFloat(0f, 1f).apply {
                duration = ms
                interpolator = DecelerateInterpolator()
                addUpdateListener {
                    val t = it.animatedValue as Float
                    px = sx + (x - sx) * t
                    py = sy + (y - sy) * t
                    invalidate()
                }
                addListener(object : AnimatorListenerAdapter() {
                    private var cancelled = false
                    override fun onAnimationCancel(a: Animator) { cancelled = true }
                    override fun onAnimationEnd(a: Animator) { if (!cancelled) then() }
                })
                start()
            }
        }

        private fun pulse(ms: Long) {
            pulseAnim?.cancel()
            if (reduced) { rippleOn = false; invalidate(); return }
            pulseAnim = ValueAnimator.ofFloat(0f, 1f).apply {
                duration = ms
                addUpdateListener { ripple = it.animatedValue as Float; rippleOn = true; invalidate() }
                addListener(object : AnimatorListenerAdapter() {
                    override fun onAnimationEnd(a: Animator) { rippleOn = false; invalidate() }
                })
                start()
            }
        }

        /**
         * Label pendek di samping kotak sorotan dan, setelah ada hasil, ikon ✓/✕ di sudut kanan atas kotak.
         * Ikon digambar dengan garis (bukan emoji) supaya sama di semua perangkat; warnanya tidak satu-satunya
         * pembeda karena bentuknya berbeda dan labelnya memuat kata "Berhasil"/"Gagal".
         */
        private fun drawHighlightTags(canvas: Canvas, r: RectF, w: Float, h: Float) {
            val a = hlAlpha.coerceIn(0f, 1f)
            val word = when (hlResult) { 1 -> "Berhasil"; -1 -> "Gagal"; else -> "" }
            val base = if (hlLabel.isNotEmpty()) hlLabel else word
            val text = if (hlLabel.isNotEmpty() && word.isNotEmpty()) "$hlLabel · $word" else base
            if (text.isNotEmpty()) {
                val maxW = w - dp(16f)
                val shown = TextUtils.ellipsize(text, tag, maxW - dp(16f), TextUtils.TruncateAt.END).toString()
                val tw = tag.measureText(shown) + dp(16f)
                val th = dp(24f)
                val left = r.left.coerceIn(dp(8f), (w - tw - dp(8f)).coerceAtLeast(dp(8f)))
                val below = r.bottom + dp(6f)
                val top = if (below + th < h - dp(8f)) below else (r.top - dp(6f) - th).coerceAtLeast(dp(8f))
                fill.color = 0xE6161018.toInt()
                fill.alpha = (a * 0xE6).toInt()
                val box = RectF(left, top, left + tw, top + th)
                canvas.drawRoundRect(box, dp(12f), dp(12f), fill)
                stroke.color = hlColor
                stroke.alpha = (a * 255).toInt()
                stroke.strokeWidth = dp(1.5f)
                canvas.drawRoundRect(box, dp(12f), dp(12f), stroke)
                tag.alpha = (a * 255).toInt()
                canvas.drawText(shown, left + dp(8f), top + dp(16f), tag)
                tag.alpha = 255
            }
            if (hlResult != 0) {
                val rad = dp(11f)
                val cx = (r.right - dp(2f)).coerceIn(rad + dp(2f), w - rad - dp(2f))
                val cy = (r.top + dp(2f)).coerceAtLeast(rad + dp(2f))
                badge.style = Paint.Style.FILL
                badge.color = hlColor
                badge.alpha = (a * 255).toInt()
                canvas.drawCircle(cx, cy, rad, badge)
                glyph.color = 0xFFFFFFFF.toInt()
                glyph.alpha = (a * 255).toInt()
                glyph.strokeWidth = dp(2.4f)
                glyphPath.reset()
                if (hlResult == 1) {
                    glyphPath.moveTo(cx - rad * 0.45f, cy + rad * 0.02f)
                    glyphPath.lineTo(cx - rad * 0.1f, cy + rad * 0.38f)
                    glyphPath.lineTo(cx + rad * 0.48f, cy - rad * 0.36f)
                } else {
                    val k = rad * 0.38f
                    glyphPath.moveTo(cx - k, cy - k); glyphPath.lineTo(cx + k, cy + k)
                    glyphPath.moveTo(cx + k, cy - k); glyphPath.lineTo(cx - k, cy + k)
                }
                canvas.drawPath(glyphPath, glyph)
            }
        }

        override fun onDraw(canvas: Canvas) {
            val w = width.toFloat()
            val h = height.toFloat()
            if (w <= 0f || h <= 0f) return

            // Bingkai bercahaya yang berputar di tepi layar.
            shader?.let {
                shaderMatrix.setRotate(angle, w / 2f, h / 2f)
                it.setLocalMatrix(shaderMatrix)
                border.shader = it
                val r = RectF(0f, 0f, w, h)
                for ((sw, a) in listOf(dp(16f) to 40, dp(9f) to 90, dp(4f) to 255)) {
                    border.strokeWidth = sw
                    border.alpha = a
                    canvas.drawRoundRect(r, dp(34f), dp(34f), border)
                }
            }

            // Sorotan elemen yang sedang dikerjakan (di bawah spanduk dan penunjuk).
            hl?.let { r ->
                val a = (hlAlpha * hlBlink).coerceIn(0f, 1f)
                rectPaint.style = Paint.Style.FILL
                rectPaint.color = hlColor
                rectPaint.alpha = (a * 55).toInt()
                canvas.drawRoundRect(r, dp(10f), dp(10f), rectPaint)
                rectPaint.style = Paint.Style.STROKE
                rectPaint.strokeWidth = dp(3f)
                rectPaint.color = hlColor
                rectPaint.alpha = (a * 255).toInt()
                canvas.drawRoundRect(r, dp(10f), dp(10f), rectPaint)
                drawHighlightTags(canvas, r, w, h)
            }

            // Spanduk status di atas layar.
            val bw = minOf(w - dp(32f), dp(380f))
            val bl = (w - bw) / 2f
            val bt = dp(52f)
            val bh = dp(54f)
            fill.color = 0xE6161018.toInt()
            canvas.drawRoundRect(RectF(bl, bt, bl + bw, bt + bh), dp(18f), dp(18f), fill)
            stroke.color = 0xFFFF9800.toInt()
            stroke.strokeWidth = dp(1.2f)
            canvas.drawRoundRect(RectF(bl, bt, bl + bw, bt + bh), dp(18f), dp(18f), stroke)
            val head = when {
                bannerStep > 0 && bannerTotal > 0 -> "🤖 AI mengendalikan HP · langkah $bannerStep dari $bannerTotal"
                bannerStep > 0 -> "🤖 AI mengendalikan HP · langkah $bannerStep"
                else -> "🤖 AI mengendalikan HP"
            }
            val tw = (bw - dp(28f))
            canvas.drawText(TextUtils.ellipsize(head, title, tw, TextUtils.TruncateAt.END).toString(),
                bl + dp(14f), bt + dp(22f), title)
            if (bannerText.isNotEmpty()) {
                canvas.drawText(TextUtils.ellipsize(bannerText, sub, tw, TextUtils.TruncateAt.END).toString(),
                    bl + dp(14f), bt + dp(42f), sub)
            }

            // Batang kemajuan tipis di dasar spanduk.
            if (bannerTotal > 0 && bannerStep > 0) {
                val frac = (bannerStep.toFloat() / bannerTotal).coerceIn(0f, 1f)
                fill.color = 0x33FFFFFF
                canvas.drawRoundRect(RectF(bl + dp(14f), bt + bh - dp(7f), bl + bw - dp(14f), bt + bh - dp(4f)), dp(2f), dp(2f), fill)
                fill.color = AiccColors.NEON
                canvas.drawRoundRect(
                    RectF(bl + dp(14f), bt + bh - dp(7f), bl + dp(14f) + (bw - dp(28f)) * frac, bt + bh - dp(4f)),
                    dp(2f), dp(2f), fill
                )
            }

            // Kartu berkas berkedip untuk aksi yang tidak punya elemen di layar (Unduhan, APK, shell).
            fileLabel?.let { name ->
                val a = (hlAlpha * hlBlink).coerceIn(0f, 1f)
                val resultWord = when (hlResult) { 1 -> " · Berhasil ✓"; -1 -> " · Gagal ✕"; else -> "" }
                val text = TextUtils.ellipsize("$fileIcon  $name$resultWord", chipText, bw - dp(28f), TextUtils.TruncateAt.END).toString()
                val cw = chipText.measureText(text) + dp(24f)
                val cl = (w - cw) / 2f
                val ct = bt + bh + dp(10f)
                val cr = RectF(cl, ct, cl + cw, ct + dp(34f))
                rectPaint.style = Paint.Style.FILL
                rectPaint.color = 0xE6161018.toInt()
                canvas.drawRoundRect(cr, dp(17f), dp(17f), rectPaint)
                rectPaint.style = Paint.Style.STROKE
                rectPaint.strokeWidth = dp(2.5f)
                rectPaint.color = hlColor
                rectPaint.alpha = (a * 255).toInt()
                canvas.drawRoundRect(cr, dp(17f), dp(17f), rectPaint)
                canvas.drawText(text, cl + dp(12f), ct + dp(22f), chipText)
            }

            // Penunjuk dan riak.
            if (pointerOn) {
                if (rippleOn) {
                    fill.color = 0xFFFF9800.toInt()
                    fill.alpha = ((1f - ripple) * 140).toInt()
                    canvas.drawCircle(px, py, dp(16f) + dp(46f) * ripple, fill)
                }
                fill.color = 0x66FF9800
                canvas.drawCircle(px, py, dp(22f), fill)
                fill.color = 0xFFFFFFFF.toInt()
                canvas.drawCircle(px, py, dp(8f), fill)
                stroke.color = 0xFFE65100.toInt()
                stroke.strokeWidth = dp(2.5f)
                canvas.drawCircle(px, py, dp(8f), stroke)
                if (pointerTag.isNotEmpty()) {
                    val tgw = tag.measureText(pointerTag) + dp(16f)
                    val tx = (px - tgw / 2f).coerceIn(dp(6f), w - tgw - dp(6f))
                    val ty = if (py > dp(170f)) py - dp(56f) else py + dp(32f)
                    fill.color = 0xE6E65100.toInt()
                    canvas.drawRoundRect(RectF(tx, ty, tx + tgw, ty + dp(24f)), dp(12f), dp(12f), fill)
                    canvas.drawText(pointerTag, tx + dp(8f), ty + dp(16f), tag)
                }
            }
        }
    }
}
