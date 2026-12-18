package com.frostbyte.wrt.overlay

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.PixelFormat
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.WindowManager

/**
 * Tombol Stop darurat yang melayang di atas semua layar selama ada agen AICC berjalan,
 * walau panel AI ditutup. Bisa digeser; ketuk = hentikan semua agen.
 */
object StopFab {
    private val ui = Handler(Looper.getMainLooper())
    private var view: DockIconView? = null
    private var wm: WindowManager? = null
    private var lastProgress = 0f
    /** Ketukan dalam 300 ms sejak tombol muncul diabaikan, supaya tidak terpicu sentuhan yang meleset. */
    private var guardUntil = 0L

    fun show(ctx: Context) {
        ui.post {
            if (view != null) return@post
            guardUntil = android.os.SystemClock.uptimeMillis() + 300
            val app = ctx.applicationContext
            val manager = app.getSystemService(Context.WINDOW_SERVICE) as WindowManager
            val d = app.resources.displayMetrics.density
            val size = (64 * d).toInt()
            val v = DockIconView(app, DockIconView.Kind.STOP).apply {
                contentDescription = "Hentikan agen AI sekarang"
                progress = lastProgress
            }
            val lp = WindowManager.LayoutParams(
                size, size,
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                // KEEP_SCREEN_ON: layar tidak padam oleh batas waktu selama agen bekerja (tombol ini hanya tampil saat itu).
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS or
                    WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON,
                PixelFormat.TRANSLUCENT
            ).apply {
                gravity = Gravity.TOP or Gravity.END
                x = (8 * d).toInt()
                y = (app.resources.displayMetrics.heightPixels * 0.35f).toInt()
            }
            attachTouch(v, lp, manager, d)
            try {
                manager.addView(v, lp)
                view = v
                wm = manager
            } catch (_: Exception) {
            }
        }
    }

    /** Perbarui cincin kemajuan: langkah ke-[step] dari [max]. Aman dipanggil dari thread mana pun. */
    fun setProgress(step: Int, max: Int) {
        val p = if (max <= 0) 0f else step.toFloat() / max
        lastProgress = p
        ui.post {
            view?.apply {
                progress = p
                contentDescription = "Hentikan agen AI sekarang. Langkah $step dari $max"
            }
        }
    }

    fun hide() {
        lastProgress = 0f
        ui.post {
            val v = view ?: return@post
            view = null
            try { wm?.removeView(v) } catch (_: Exception) {}
            wm = null
        }
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun attachTouch(v: DockIconView, lp: WindowManager.LayoutParams, manager: WindowManager, d: Float) {
        var downX = 0f
        var downY = 0f
        var startX = 0
        var startY = 0
        var moved = false
        var guarded = false
        v.setOnTouchListener { _, e ->
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    v.setPress(true)
                    v.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
                    downX = e.rawX; downY = e.rawY
                    startX = lp.x; startY = lp.y
                    moved = false
                    guarded = android.os.SystemClock.uptimeMillis() < guardUntil
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = e.rawX - downX
                    val dy = e.rawY - downY
                    if (Math.abs(dx) > 8 * d || Math.abs(dy) > 8 * d) moved = true
                    if (moved) {
                        // Gravity END: x dihitung dari tepi kanan, jadi digeser berlawanan.
                        lp.x = (startX - dx).toInt().coerceAtLeast(0)
                        lp.y = (startY + dy).toInt().coerceAtLeast(0)
                        try { manager.updateViewLayout(v, lp) } catch (_: Exception) {}
                    }
                }
                MotionEvent.ACTION_UP -> {
                    v.setPress(false)
                    if (!moved && !guarded) {
                        v.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                        AgentControl.stopAll()
                    }
                }
                MotionEvent.ACTION_CANCEL -> v.setPress(false)
            }
            true
        }
    }
}
