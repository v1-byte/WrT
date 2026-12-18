package com.frostbyte.wrt.overlay

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView

/**
 * Lapisan atur-ukuran ala crop di atas kolom W Engine yang terbuka: bingkai tipis, garis bantu sepertiga, siku
 * oranye di empat sudut, dan pegangan putih di tengah tiap sisi. Tarik sisi atau sudut untuk mengubah ukuran,
 * tarik bagian tengah untuk memindahkan kolom. Di tengah ada ukuran saat ini (dp), tombol Reset dan Selesai.
 *
 * Lapisan ini hanya menggambar dan melaporkan tarikan; hitungan ukuran ada di [PanelBounds] dan jendelanya
 * diubah oleh [OverlayService]. Selisih tarikan dilaporkan sebagai selisih TOTAL sejak jari menyentuh, dalam
 * koordinat layar (rawX/rawY), karena jendela ikut bergerak saat ditarik.
 */
internal class CropFrameLayout(ctx: Context) : FrameLayout(ctx) {
    var onDragStart: ((PanelHandle) -> Unit)? = null
    var onDrag: ((PanelHandle, Int, Int) -> Unit)? = null
    var onDragEnd: (() -> Unit)? = null
    var onReset: (() -> Unit)? = null
    var onDone: (() -> Unit)? = null

    private val d = ctx.resources.displayMetrics.density
    private var active: PanelHandle? = null
    private var downX = 0f
    private var downY = 0f

    private val radius = CARD_RADIUS_DP * d
    private val rect = RectF()
    private val path = Path()

    private val scrim = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL; color = 0x55000000 }
    private val frame = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE; strokeWidth = 1.2f * d; color = 0xCCFFFFFF.toInt()
    }
    private val grid = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 0.8f * d }
    private val bracket = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE; strokeWidth = 3.5f * d; color = ORANGE
        strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND
    }
    private val bar = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE; strokeWidth = 4f * d; color = 0xFFFFFFFF.toInt(); strokeCap = Paint.Cap.ROUND
    }

    private val sizeText: TextView
    private val hintText: TextView

    init {
        setWillNotDraw(false)
        fun dp(v: Int) = (v * d).toInt()
        val wc = ViewGroup.LayoutParams.WRAP_CONTENT

        sizeText = TextView(ctx).apply {
            setTextColor(0xFFFFFFFF.toInt()); textSize = 13f; gravity = Gravity.CENTER
            typeface = android.graphics.Typeface.create(android.graphics.Typeface.DEFAULT, android.graphics.Typeface.BOLD)
        }
        hintText = TextView(ctx).apply {
            setTextColor(0xCCFFFFFF.toInt()); textSize = 11f; gravity = Gravity.CENTER
            text = "Seret sisi atau sudut untuk mengubah ukuran.\nSeret bagian tengah untuk memindahkan."
        }
        fun pill(label: String, filled: Boolean, click: () -> Unit) = TextView(ctx).apply {
            text = label
            textSize = 12.5f
            gravity = Gravity.CENTER
            setTextColor(if (filled) 0xFF1A1206.toInt() else 0xFFF2F4F8.toInt())
            setPadding(dp(18), 0, dp(18), 0)
            minHeight = dp(44)
            background = GradientDrawable().apply {
                cornerRadius = dp(CONTROL_RADIUS_DP).toFloat()
                if (filled) setColor(ORANGE) else { setColor(0x33FFFFFF); setStroke(dp(1), 0x66FFFFFF) }
            }
            isClickable = true
            setOnClickListener { click() }
        }
        val buttons = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            addView(pill("Reset", false) { onReset?.invoke() }, LinearLayout.LayoutParams(wc, wc))
            addView(pill("Selesai", true) { onDone?.invoke() }, LinearLayout.LayoutParams(wc, wc).apply { leftMargin = dp(10) })
        }
        val controls = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(24), 0, dp(24), 0)
            addView(sizeText, LinearLayout.LayoutParams(wc, wc))
            addView(hintText, LinearLayout.LayoutParams(wc, wc).apply { topMargin = dp(4); bottomMargin = dp(8) })
            addView(buttons, LinearLayout.LayoutParams(wc, wc).apply { topMargin = dp(4) })
        }
        addView(controls, FrameLayout.LayoutParams(wc, wc, Gravity.CENTER))
    }

    /** Tampilkan ukuran saat ini di tengah bingkai. */
    fun setSizeDp(wDp: Int, hDp: Int) {
        sizeText.text = "$wDp × $hDp dp"
    }

    override fun onSizeChanged(w: Int, h: Int, ow: Int, oh: Int) {
        super.onSizeChanged(w, h, ow, oh)
        // Di bingkai yang pendek, petunjuk disembunyikan supaya tombol tetap muat.
        hintText.visibility = if (h < (230 * d).toInt()) View.GONE else View.VISIBLE
    }

    // ---------- Sentuhan: hanya yang tidak diambil tombol sampai ke sini ----------

    override fun onTouchEvent(e: MotionEvent): Boolean {
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                val h = PanelBounds.hit(e.x, e.y, width.toFloat(), height.toFloat(), EDGE_SLOP_DP * d)
                active = h
                downX = e.rawX
                downY = e.rawY
                parent?.requestDisallowInterceptTouchEvent(true)
                onDragStart?.invoke(h)
                invalidate()
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                val h = active ?: return true
                onDrag?.invoke(h, (e.rawX - downX).toInt(), (e.rawY - downY).toInt())
                return true
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                if (active != null) {
                    active = null
                    onDragEnd?.invoke()
                    invalidate()
                }
                return true
            }
        }
        return super.onTouchEvent(e)
    }

    // ---------- Gambar ----------

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val w = width.toFloat()
        val h = height.toFloat()
        if (w <= 0f || h <= 0f) return

        // Peredam cahaya di atas kolom, mengikuti sudut bulat kartu.
        canvas.drawRoundRect(0f, 0f, w, h, radius, radius, scrim)

        val inset = 1.5f * d
        val l = inset
        val t = inset
        val r = w - inset
        val b = h - inset
        rect.set(l, t, r, b)
        canvas.drawRoundRect(rect, radius, radius, frame)

        // Garis bantu sepertiga; lebih jelas selama ditarik, seperti alat crop.
        grid.color = if (active != null) 0x66FFFFFF else 0x24FFFFFF
        for (i in 1..2) {
            val x = l + (r - l) * i / 3f
            val y = t + (b - t) * i / 3f
            canvas.drawLine(x, t + radius * 0.5f, x, b - radius * 0.5f, grid)
            canvas.drawLine(l + radius * 0.5f, y, r - radius * 0.5f, y, grid)
        }

        // Siku oranye di empat sudut, mengikuti lengkung sudut kartu.
        val arm = 26f * d
        val rr = radius - inset
        bracket.color = ORANGE
        bracket.strokeWidth = 3.5f * d
        drawBracket(canvas, l, t, r, b, arm, rr, PanelHandle.TOP_LEFT)
        drawBracket(canvas, l, t, r, b, arm, rr, PanelHandle.TOP_RIGHT)
        drawBracket(canvas, l, t, r, b, arm, rr, PanelHandle.BOTTOM_RIGHT)
        drawBracket(canvas, l, t, r, b, arm, rr, PanelHandle.BOTTOM_LEFT)

        // Pegangan putih di tengah tiap sisi.
        val cx = w / 2f
        val cy = h / 2f
        val half = 14f * d
        drawBar(canvas, cx - half, t, cx + half, t, PanelHandle.TOP)
        drawBar(canvas, cx - half, b, cx + half, b, PanelHandle.BOTTOM)
        drawBar(canvas, l, cy - half, l, cy + half, PanelHandle.LEFT)
        drawBar(canvas, r, cy - half, r, cy + half, PanelHandle.RIGHT)
    }

    private fun drawBar(c: Canvas, x1: Float, y1: Float, x2: Float, y2: Float, which: PanelHandle) {
        val on = active == which
        bar.color = if (on) ORANGE_LIGHT else 0xFFFFFFFF.toInt()
        bar.strokeWidth = (if (on) 6f else 4f) * d
        c.drawLine(x1, y1, x2, y2, bar)
    }

    private fun drawBracket(
        c: Canvas, l: Float, t: Float, r: Float, b: Float, arm: Float, rr: Float, which: PanelHandle,
    ) {
        val on = active == which
        bracket.color = if (on) ORANGE_LIGHT else ORANGE
        bracket.strokeWidth = (if (on) 5f else 3.5f) * d
        path.rewind()
        when (which) {
            PanelHandle.TOP_LEFT -> {
                path.moveTo(l, t + arm); path.lineTo(l, t + rr)
                path.arcTo(l, t, l + 2 * rr, t + 2 * rr, 180f, 90f, false)
                path.lineTo(l + arm, t)
            }
            PanelHandle.TOP_RIGHT -> {
                path.moveTo(r - arm, t); path.lineTo(r - rr, t)
                path.arcTo(r - 2 * rr, t, r, t + 2 * rr, 270f, 90f, false)
                path.lineTo(r, t + arm)
            }
            PanelHandle.BOTTOM_RIGHT -> {
                path.moveTo(r, b - arm); path.lineTo(r, b - rr)
                path.arcTo(r - 2 * rr, b - 2 * rr, r, b, 0f, 90f, false)
                path.lineTo(r - arm, b)
            }
            else -> { // BOTTOM_LEFT
                path.moveTo(l + arm, b); path.lineTo(l + rr, b)
                path.arcTo(l, b - 2 * rr, l + 2 * rr, b, 90f, 90f, false)
                path.lineTo(l, b - arm)
            }
        }
        c.drawPath(path, bracket)
    }

    companion object {
        /** Radius sudut kartu kolom (dp); dipakai bersama oleh kartu dan bingkai ini. */
        const val CARD_RADIUS_DP = 18f

        /** Lebar zona tepi yang bisa ditarik (dp). Zona sudut 1,6 kali lebih besar. */
        const val EDGE_SLOP_DP = 22f

        private val ORANGE = 0xFFFF8A1F.toInt()
        private val ORANGE_LIGHT = 0xFFFFC27A.toInt()
    }
}
