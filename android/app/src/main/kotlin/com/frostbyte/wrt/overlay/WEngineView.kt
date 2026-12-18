package com.frostbyte.wrt.overlay

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.text.TextPaint
import android.text.TextUtils
import android.view.View
import com.frostbyte.wrt.R
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Badge W-Enggine (logo gambar, bukan teks): kapsul status jaringan yang tetap di atas layar.
 *
 *   [▂▄▆█]  [logo W-Enggine]    Wi-Fi  -58 dBm
 *           Nama perangkat      ↓ 1.2 MB/s  ↑ 80 KB/s
 *
 * Desain tenang dan terbaca (bukan hiasan):
 *  - Latar gelap pekat dengan garis tepi tipis netral; tidak ada bingkai berputar atau gradasi teks.
 *  - Warna hanya untuk MAKNA: hijau = baik, kuning = sedang, merah = lemah, abu-abu = offline.
 *  - Angka memakai lebar tetap (tabular), jadi teks tidak bergoyang saat nilainya berubah.
 *  - Unduh dan unggah sama-sama tampil.
 *  - Tidak ada animasi yang berjalan terus: batang sinyal hanya bergerak halus saat levelnya berubah,
 *    setelah itu tidak ada gambar ulang selain pembaruan tiap detik (hemat baterai).
 *
 * Dua bentuk: kapsul mandiri (tertutup) dan [embedded] = kepala kolom rinci (terbuka). Pada bentuk kedua latar
 * dan garis tepi kapsul tidak digambar (kolom induk yang menggambarnya) dan lebarnya mengikuti kolom, sedangkan
 * isinya (sinyal, nama perangkat, dBm, kecepatan) tetap hidup dan sama persis.
 */
internal class WEngineView(ctx: Context) : View(ctx) {

    /** Satu potret keadaan jaringan untuk digambar. */
    data class Snapshot(
        val device: String,
        /** "Wi-Fi", "Seluler", "LAN", dst. */
        val link: String,
        /** 0..4 bila diketahui, -1 bila sistem tidak memberi tahu. */
        val level: Int,
        /** Kekuatan sinyal dalam dBm bila tersedia. */
        val dbm: Int?,
        val downBps: Long,
        val upBps: Long,
        val online: Boolean,
    )

    /** True = kepala kolom rinci: tanpa latar/tepi kapsul, lebar mengikuti induk. */
    var embedded: Boolean = false
        set(value) {
            if (field == value) return
            field = value
            requestLayout()
            invalidate()
        }

    /**
     * Warna kapsul: gelap (bawaan) atau terang, mengikuti tema W-Enggine ([OverlayTheme.isDark]).
     * Mengganti palet memperbarui cat, warna logo (tetap logo gambar di semua tema), dan gambar ulang.
     */
    var palette: OverlayTheme.EnginePalette = OverlayTheme.DARK_ENGINE
        set(value) {
            if (field === value) return
            field = value
            applyPaletteColors()
            if (height > 0) buildBackground(height)
            requestLayout()
            invalidate()
        }

    private val density = ctx.resources.displayMetrics.density
    private fun dp(v: Float) = v * density

    private var snap = Snapshot("", "", -1, null, 0L, 0L, false)
    private val barFill = FloatArray(BARS)
    private var barTarget = 0
    private var lastDesc = ""

    private val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val edgePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val barPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }

    private val boldFace = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
    private val mediumFace = Typeface.create("sans-serif-medium", Typeface.NORMAL)

    /** Merek: "W" oranye (penanda merek satu-satunya), "ENGINE" putih. */
    private val brandPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = boldFace
        textSize = dp(11f)
        letterSpacing = 0.10f
        color = OverlayTheme.DARK_ENGINE.primary
    }
    private val brandMarkPaint = TextPaint(brandPaint).apply { color = OverlayTheme.DARK_ENGINE.orange }
    private val devicePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = dp(10f)
        color = OverlayTheme.DARK_ENGINE.muted
    }
    private val linkPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = mediumFace
        textSize = dp(10.5f)
        textAlign = Paint.Align.RIGHT
        color = OverlayTheme.DARK_ENGINE.primary
        fontFeatureSettings = "tnum"
    }
    private val valuePaint = TextPaint(linkPaint)
    private val speedPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = dp(10f)
        color = OverlayTheme.DARK_ENGINE.muted
        textAlign = Paint.Align.RIGHT
        fontFeatureSettings = "tnum"
    }

    private val rect = RectF()
    private val barRect = RectF()

    /** Kilau tepi saat kapsul "mendarat" setelah kolom ditutup: 0 = awal kilau, 1 = selesai/tidak ada. */
    private var pulseT = 1f
    private var pulser: ValueAnimator? = null
    private val pulsePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }

    /** Kilau oranye singkat di tepi kapsul yang memudar. Hanya untuk kapsul mandiri. */
    fun pulse() {
        pulser?.cancel()
        pulser = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = 650
            addUpdateListener { pulseT = it.animatedValue as Float; invalidate() }
            start()
        }
    }

    /** Lebar alami kapsul mandiri (px), tanpa batas layar; dipakai animasi tutup sebagai lebar tujuan. */
    fun naturalWidth(): Int = (hPad + barsW + gap + deviceColW() + gap + rightColW + hPad).toInt()

    // Ukuran tetap supaya badge tidak berubah lebar tiap detik.
    private val hPad = dp(12f)
    private val barsW = BARS * dp(4f) + (BARS - 1) * dp(2.5f)
    private val gap = dp(10f)
    /** Logo W-Enggine asli (res/drawable-nodpi/w_engine_logo.webp: "W" oranye, "Enggine" putih). Null → kembali ke teks. */
    private val logo: Bitmap? = loadLogo(ctx)
    /** Logo yang sudah diwarnai ulang mengikuti [palette]; inilah yang digambar, jadi logo tampil di tema gelap maupun terang. */
    private var tinted: Bitmap? = logo?.let { tintedFor(it, palette) }
    private val logoH = dp(14f)
    private val logoW = logo?.let { logoH * it.width / it.height } ?: 0f
    private val logoSrc = Rect()
    private val logoDst = RectF()
    private val logoPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    /** Logo gambar dipakai di semua tema; teks hanya cadangan bila gambarnya gagal dimuat. */
    private fun showLogo(): Boolean = tinted != null
    private val brandW: Float get() = if (showLogo()) logoW else brandPaint.measureText(BRAND)
    private val markW = brandPaint.measureText("W")
    private val rightColW = max(
        linkPaint.measureText("Seluler  -100 dBm"),
        speedPaint.measureText("↓ 99.9 MB/s  ↑ 99.9 MB/s")
    )

    /** Gerak halus batang sinyal; berhenti sendiri begitu semua batang sampai tujuan. */
    private val stepper = object : Runnable {
        override fun run() {
            stepBars()
            invalidate()
            if (!settled()) postOnAnimation(this)
        }
    }

    init {
        isClickable = true
        isFocusable = true
    }

    /** Terapkan warna palet ke semua cat teks. Latar dan garis tepi dibaca langsung dari [palette] saat menggambar. */
    private fun applyPaletteColors() {
        val p = palette
        brandPaint.color = p.primary
        brandMarkPaint.color = p.orange
        devicePaint.color = p.muted
        linkPaint.color = p.primary
        valuePaint.color = p.primary
        speedPaint.color = p.muted
        logo?.let { tinted = tintedFor(it, p) }
    }

    private fun buildBackground(h: Int) {
        bgPaint.shader = LinearGradient(
            0f, 0f, 0f, h.toFloat(), palette.bgTop, palette.bgBottom, Shader.TileMode.CLAMP
        )
    }

    /** Terima potret terbaru. Aman dipanggil tiap detik. */
    fun update(s: Snapshot) {
        val old = snap
        snap = s
        barTarget = when {
            !s.online -> 0
            s.level < 0 -> 2
            else -> s.level.coerceIn(0, BARS)
        }
        removeCallbacks(stepper)
        if (!settled()) postOnAnimation(stepper)
        if (old.device != s.device) requestLayout()
        val desc = describe(s)
        if (desc != lastDesc) { lastDesc = desc; contentDescription = desc }
        invalidate()
    }

    private fun describe(s: Snapshot): String {
        if (!s.online) return "W Engine. Perangkat ${s.device}. Offline."
        val q = when {
            s.level < 0 -> "kekuatan sinyal tidak diketahui"
            s.level >= 4 -> "sinyal sangat kuat"
            s.level == 3 -> "sinyal baik"
            s.level == 2 -> "sinyal sedang"
            else -> "sinyal lemah"
        }
        val db = s.dbm?.let { ", $it dBm" } ?: ""
        return "W Engine. Perangkat ${s.device}. ${s.link}, $q$db. " +
            "Unduh ${fmtRate(s.downBps)}. Unggah ${fmtRate(s.upBps)}."
    }

    private fun target(i: Int) = if (i < barTarget) 1f else 0f

    private fun settled(): Boolean = (0 until BARS).all { abs(target(it) - barFill[it]) < 0.001f }

    private fun stepBars() {
        for (i in 0 until BARS) {
            val t = target(i)
            val d = t - barFill[i]
            barFill[i] = if (abs(d) < 0.02f) t else barFill[i] + d * 0.22f
        }
    }

    // ---------- Ukuran & siklus hidup ----------

    private fun deviceColW(): Float =
        max(brandW, min(devicePaint.measureText(snap.device), dp(96f)))

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val want = hPad + barsW + gap + deviceColW() + gap + rightColW + hPad
        if (embedded) {
            val mode = MeasureSpec.getMode(widthMeasureSpec)
            val size = MeasureSpec.getSize(widthMeasureSpec)
            setMeasuredDimension(if (mode == MeasureSpec.UNSPECIFIED) want.toInt() else size, dp(40f).toInt())
            return
        }
        val cap = resources.displayMetrics.widthPixels * 0.92f
        setMeasuredDimension(min(want, cap).toInt(), dp(40f).toInt())
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        buildBackground(h)
    }

    override fun onDetachedFromWindow() {
        removeCallbacks(stepper)
        pulser?.cancel()
        pulser = null
        super.onDetachedFromWindow()
    }

    // ---------- Gambar ----------

    /** Warna bermakna: hijau baik, kuning sedang, merah lemah, abu-abu offline/tidak diketahui. */
    private fun tone(): Int = toneFor(snap, palette)

    override fun onDraw(canvas: Canvas) {
        val w = width.toFloat()
        val h = height.toFloat()
        if (w <= 0f || h <= 0f) return
        val r = h / 2f
        val inset = dp(1f)
        rect.set(inset, inset, w - inset, h - inset)

        // Latar kapsul + garis tepi tipis netral (kepala kolom rinci tidak menggambarnya: kolom induk yang menggambar)
        if (!embedded) {
            canvas.drawRoundRect(rect, r, r, bgPaint)
            edgePaint.color = palette.edge
            edgePaint.strokeWidth = dp(1f)
            canvas.drawRoundRect(rect, r, r, edgePaint)
            if (pulseT < 1f) {
                val k = 1f - pulseT
                pulsePaint.color = (palette.orange and 0x00FFFFFF) or ((255 * k).toInt().coerceIn(0, 255) shl 24)
                pulsePaint.strokeWidth = dp(1f + 2.5f * k)
                canvas.drawRoundRect(rect, r, r, pulsePaint)
            }
        }

        val tone = tone()

        // Batang sinyal
        val barW = dp(4f)
        val barGap = dp(2.5f)
        val tallest = dp(18f)
        val baseY = (h + tallest) / 2f
        for (i in 0 until BARS) {
            val bh = dp(BAR_H[i])
            val left = hPad + i * (barW + barGap)
            barRect.set(left, baseY - bh, left + barW, baseY)
            barPaint.color = palette.barOff
            canvas.drawRoundRect(barRect, dp(1.5f), dp(1.5f), barPaint)
            val f = barFill[i]
            if (f > 0.01f) {
                barPaint.color = (tone and 0x00FFFFFF) or ((255 * f).toInt().coerceIn(0, 255) shl 24)
                canvas.drawRoundRect(barRect, dp(1.5f), dp(1.5f), barPaint)
            }
        }

        // Teks
        val colX = hPad + barsW + gap
        val rightX = w - hPad
        val devAvail = max(dp(30f), rightX - rightColW - gap - colX)
        val row1 = h / 2f - dp(1.5f)
        val row2 = h / 2f + dp(11.5f)

        val lg = tinted
        if (lg != null) {
            logoSrc.set(0, 0, lg.width, lg.height)
            logoDst.set(colX, row1 - dp(12f), colX + logoW, row1 - dp(12f) + logoH)
            canvas.drawBitmap(lg, logoSrc, logoDst, logoPaint)
        } else {
            canvas.drawText("W", colX, row1, brandMarkPaint)
            canvas.drawText(BRAND_TAIL, colX + markW, row1, brandPaint)
        }

        val dev = TextUtils.ellipsize(snap.device, devicePaint, devAvail, TextUtils.TruncateAt.END)
        canvas.drawText(dev, 0, dev.length, colX, row2, devicePaint)

        // Kanan atas: jenis sambungan (putih) + nilai dBm (warna status), rata kanan.
        if (!snap.online) {
            valuePaint.color = palette.gray
            canvas.drawText("OFFLINE", rightX, row1, valuePaint)
        } else if (snap.dbm != null) {
            val value = "${snap.dbm} dBm"
            valuePaint.color = tone
            canvas.drawText(value, rightX, row1, valuePaint)
            val vw = valuePaint.measureText(value)
            canvas.drawText(snap.link, rightX - vw - dp(6f), row1, linkPaint)
        } else {
            canvas.drawText(snap.link, rightX, row1, linkPaint)
        }

        // Kanan bawah: unduh dan unggah.
        canvas.drawText(
            if (snap.online) "↓ ${fmtRate(snap.downBps)}  ↑ ${fmtRate(snap.upBps)}" else "—",
            rightX, row2, speedPaint
        )
    }

    companion object {
        @Volatile private var logoCache: Bitmap? = null
        /** Logo berwarna per palet (kunci: warna utama + oranye). Hanya dua palet, jadi kecil; diakses dari thread utama. */
        private val tintCache = HashMap<Long, Bitmap>()

        @Volatile private var markCache: Bitmap? = null
        /** Lambang "W" berwarna per palet; terpisah dari [tintCache] karena kuncinya sama dengan logo penuh. */
        private val markTintCache = HashMap<Long, Bitmap>()

        /** Logo [src] yang "Enggine"-nya memakai warna utama [p] dan "W"-nya oranye [p]. Dibuat sekali per palet. */
        private fun tintedFor(
            src: Bitmap,
            p: OverlayTheme.EnginePalette,
            cache: HashMap<Long, Bitmap> = tintCache,
        ): Bitmap {
            val key = (p.primary.toLong() shl 32) or (p.orange.toLong() and 0xFFFFFFFFL)
            cache[key]?.let { return it }
            val px = IntArray(src.width * src.height)
            src.getPixels(px, 0, src.width, 0, 0, src.width, src.height)
            val out = Bitmap.createBitmap(
                LogoTint.tint(px, p.primary, p.orange), src.width, src.height, Bitmap.Config.ARGB_8888
            )
            cache[key] = out
            return out
        }

        /** Lambang "W" saja (res/drawable-nodpi/w_engine_mark.webp), dimuat sekali. Null bila gagal. */
        private fun loadMark(ctx: Context): Bitmap? {
            markCache?.let { return it }
            return try {
                BitmapFactory.decodeResource(ctx.resources, R.drawable.w_engine_mark).also { markCache = it }
            } catch (_: Throwable) {
                null
            }
        }

        /**
         * Lambang "W" yang diwarnai menurut palet [p], untuk kotak kecil di tepi layar (tulisan "Enggine" tidak
         * terbaca sekecil itu). Dibuat sekali per palet. Null bila gambarnya gagal dimuat.
         */
        internal fun markFor(ctx: Context, p: OverlayTheme.EnginePalette): Bitmap? {
            val src = loadMark(ctx) ?: return null
            return tintedFor(src, p, markTintCache)
        }

        /** Logo W-Enggine dimuat sekali lalu dipakai bersama (kapsul dan kepala kolom). Null bila gagal → teks. */
        private fun loadLogo(ctx: Context): Bitmap? {
            logoCache?.let { return it }
            return try {
                BitmapFactory.decodeResource(ctx.resources, R.drawable.w_engine_logo).also { logoCache = it }
            } catch (_: Throwable) {
                null
            }
        }

        private const val BARS = 4
        private const val BRAND = "W ENGINE"
        private const val BRAND_TAIL = " ENGINE"
        private val BAR_H = floatArrayOf(6f, 10f, 14f, 18f)


        /** Warna bermakna untuk satu potret: hijau baik, kuning sedang, merah lemah, abu-abu offline/tidak diketahui. */
        fun toneFor(s: Snapshot, p: OverlayTheme.EnginePalette = OverlayTheme.DARK_ENGINE): Int = when {
            !s.online -> p.gray
            s.level < 0 -> p.unknown
            s.level >= 3 -> p.good
            s.level == 2 -> p.amber
            else -> p.red
        }

        /** Kualitas sinyal dalam kata, untuk daftar rinci. */
        fun signalWord(s: Snapshot): String = when {
            !s.online -> "Offline"
            s.level < 0 -> "Tidak diketahui"
            s.level >= 4 -> "Sangat kuat"
            s.level == 3 -> "Baik"
            s.level == 2 -> "Sedang"
            else -> "Lemah"
        }

        /** Kecepatan byte per detik jadi teks pendek. */
        fun fmtRate(bps: Long): String = when {
            bps < 1024L -> "$bps B/s"
            bps < 1024L * 1024L -> String.format(Locale.US, "%.0f KB/s", bps / 1024.0)
            else -> String.format(Locale.US, "%.1f MB/s", bps / 1048576.0)
        }
    }
}
