package com.frostbyte.identityshield.overlay

import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.IBinder
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.WindowManager
import android.widget.TextView
import android.widget.Toast
import com.frostbyte.identityshield.browser.BrowserBridge
import com.frostbyte.identityshield.profiles.ProfileManager

/**
 * Ikon melayang di atas aplikasi. Ketuk = acak identitas browser + muat ulang halaman.
 * Tekan lama = tutup ikon. Geser untuk memindahkan.
 */
class OverlayService : Service() {
    private var wm: WindowManager? = null
    private var icon: TextView? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (icon == null && Settings.canDrawOverlays(this)) show()
        return START_NOT_STICKY
    }

    private fun show() {
        val manager = ProfileManager(this)
        wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        val size = (56 * resources.displayMetrics.density).toInt()
        val lp = WindowManager.LayoutParams(
            size, size, WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE, PixelFormat.TRANSLUCENT
        ).apply { gravity = Gravity.TOP or Gravity.START; x = 24; y = 300 }

        val v = TextView(this).apply {
            text = "\uD83D\uDEE1"; textSize = 24f; gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(0xCC1E88E5.toInt()) }
        }
        var dx = 0f; var dy = 0f; var sx = 0; var sy = 0; var moved = false; var downAt = 0L
        v.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> { dx = e.rawX; dy = e.rawY; sx = lp.x; sy = lp.y; moved = false; downAt = System.currentTimeMillis() }
                MotionEvent.ACTION_MOVE -> {
                    val mx = (e.rawX - dx).toInt(); val my = (e.rawY - dy).toInt()
                    if (Math.abs(mx) > 8 || Math.abs(my) > 8) moved = true
                    lp.x = sx + mx; lp.y = sy + my; wm?.updateViewLayout(v, lp)
                }
                MotionEvent.ACTION_UP -> if (!moved) {
                    if (System.currentTimeMillis() - downAt > 700) stopSelf()
                    else {
                        val p = manager.randomizeAndSave()
                        BrowserBridge.reload?.invoke()
                        Toast.makeText(this, "Identitas baru: ${p.name} (${p.timezone})", Toast.LENGTH_SHORT).show()
                    }
                }
            }
            true
        }
        icon = v
        wm?.addView(v, lp)
    }

    override fun onDestroy() {
        icon?.let { wm?.removeView(it) }
        icon = null
        super.onDestroy()
    }
}
