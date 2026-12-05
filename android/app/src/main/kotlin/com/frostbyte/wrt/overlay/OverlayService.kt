package com.frostbyte.wrt.overlay

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.app.NotificationCompat
import com.frostbyte.wrt.MainActivity
import com.frostbyte.wrt.R
import androidx.core.content.ContextCompat
import com.frostbyte.wrt.location.MockLocationService
import com.frostbyte.wrt.location.MockLocationState

/**
 * Floating status: compact shield icon, tap expands panel with network + active systems.
 */
class OverlayService : Service() {
    private var wm: WindowManager? = null
    private var root: LinearLayout? = null
    private var expanded = false
    private var lines: List<String> = emptyList()

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            OverlayState.setWanted(this, false)
            hide()
            stopForegroundCompat()
            stopSelf()
            return START_NOT_STICKY
        }
        // Dijalankan sebagai foreground service agar overlay tidak dimatikan sistem
        // saat app di latar belakang. Wajib dipanggil cepat setelah startForegroundService().
        startForeground(NOTIF_ID, buildNotification())
        if (!Settings.canDrawOverlays(this)) {
            stopForegroundCompat()
            stopSelf()
            return START_NOT_STICKY
        }
        if (intent == null && !OverlayState.isWanted(this)) {
            // Dimulai ulang sistem, tetapi pengguna sudah mematikan panel.
            stopForegroundCompat()
            stopSelf()
            return START_NOT_STICKY
        }
        if (intent?.action == ACTION_UPDATE) {
            OverlayState.setWanted(this, true)
            val raw = intent.getStringExtra(EXTRA_LINES) ?: ""
            lines = raw.split('\n').filter { it.isNotBlank() }
            if (root != null) refreshPanel() else show()
        } else if (root == null) {
            show()
        }
        return START_STICKY
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    private fun buildNotification(): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Overlay status WRT", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val open = PendingIntent.getActivity(this, 10, Intent(this, MainActivity::class.java), flags)
        val stop = PendingIntent.getService(
            this, 11,
            Intent(this, OverlayService::class.java).setAction(ACTION_STOP), flags
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("WRT")
            .setContentText("Overlay status aktif")
            .setSmallIcon(R.drawable.ic_stat_wrt)
            .setContentIntent(open)
            .addAction(0, "Tutup", stop)
            .setOngoing(true)
            .build()
    }

    private fun networkLabel(): String {
        return try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val n = cm.activeNetwork ?: return "Jaringan: tidak ada"
            val caps = cm.getNetworkCapabilities(n) ?: return "Jaringan: tidak diketahui"
            val parts = mutableListOf<String>()
            when {
                caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> parts.add("Wi‑Fi")
                caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> parts.add("Seluler")
                caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> parts.add("Ethernet")
                else -> parts.add("Lainnya")
            }
            if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)) {
                parts.add("terhubung")
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val kbps = caps.linkDownstreamBandwidthKbps
                if (kbps > 0) parts.add("~${kbps / 1000} Mbps↓")
            }
            "Jaringan: ${parts.joinToString(" · ")}"
        } catch (e: Exception) {
            "Jaringan: error"
        }
    }

    private fun buildContent(): List<String> {
        val out = mutableListOf<String>()
        out.add(networkLabel())
        val mock = MockLocationState.snapshot(this)
        if (mock["active"] == true) {
            out.add("✓ Mock location")
        } else {
            out.add("○ Mock location")
        }
        out.addAll(lines)
        if (lines.isEmpty()) {
            out.add("✓ Overlay WRT")
        }
        return out
    }

    private fun show() {
        wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        val density = resources.displayMetrics.density
        val pad = (10 * density).toInt()

        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad, pad, pad)
            background = GradientDrawable().apply {
                cornerRadius = 16 * density
                setColor(0xEE000000.toInt())
                setStroke((1 * density).toInt(), 0x66FFFFFF)
            }
        }

        val title = ImageView(this).apply {
            setImageResource(R.drawable.wrt_logo_small)
            adjustViewBounds = true
            scaleType = ImageView.ScaleType.FIT_START
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, (16 * density).toInt()
            ).apply { bottomMargin = (4 * density).toInt() }
        }
        container.addView(title)

        val body = TextView(this).apply {
            tag = "body"
            setTextColor(0xFFE0E0E0.toInt())
            textSize = 11f
            visibility = View.GONE
        }
        container.addView(body)

        val hint = TextView(this).apply {
            tag = "hint"
            text = "ketuk: status · tahan: tutup"
            setTextColor(0xFF9E9E9E.toInt())
            textSize = 9f
        }
        container.addView(hint)

        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = 24
            y = 280
        }

        var dx = 0f; var dy = 0f; var sx = 0; var sy = 0
        var moved = false; var downAt = 0L

        container.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    dx = e.rawX; dy = e.rawY; sx = lp.x; sy = lp.y
                    moved = false; downAt = System.currentTimeMillis()
                }
                MotionEvent.ACTION_MOVE -> {
                    val mx = (e.rawX - dx).toInt()
                    val my = (e.rawY - dy).toInt()
                    if (kotlin.math.abs(mx) > 8 || kotlin.math.abs(my) > 8) moved = true
                    lp.x = sx + mx; lp.y = sy + my
                    wm?.updateViewLayout(container, lp)
                }
                MotionEvent.ACTION_UP -> {
                    if (!moved) {
                        if (System.currentTimeMillis() - downAt > 700) {
                            OverlayState.setWanted(this, false)
                            hide(); stopSelf()
                        } else {
                            expanded = !expanded
                            refreshPanel()
                        }
                    }
                }
            }
            true
        }

        root = container
        wm?.addView(container, lp)
        alive = true
        OverlayState.setActive(this, true)
        showDock()
        refreshPanel()
    }

    private fun refreshPanel() {
        val container = root ?: return
        val body = container.findViewWithTag<TextView>("body")
        val hint = container.findViewWithTag<TextView>("hint")
        val content = buildContent().joinToString("\n")
        body?.text = content
        if (expanded) {
            body?.visibility = View.VISIBLE
            hint?.text = "ketuk: ciutkan · tahan: tutup"
        } else {
            body?.visibility = View.GONE
            hint?.text = "ketuk: status · tahan: tutup"
        }
    }

    private fun hide() {
        hideDock()
        try { root?.let { wm?.removeView(it) } } catch (_: Exception) {}
        root = null
        expanded = false
        alive = false
        OverlayState.setActive(this, false)
    }

    // ---------- Tombol melayang: AI dan lokasi tiruan on/off ----------
    private var dock: LinearLayout? = null
    private var dockMock: TextView? = null
    private val ui = android.os.Handler(android.os.Looper.getMainLooper())
    private val pollDock = object : Runnable {
        override fun run() {
            refreshDock()
            if (dock != null) ui.postDelayed(this, 1500)
        }
    }

    private fun showDock() {
        val density = resources.displayMetrics.density
        val size = (48 * density).toInt()
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = 24
            y = 640
        }
        // Geser tombol; ketuk tanpa geser = jalankan aksinya.
        var dx = 0f; var dy = 0f; var sx = 0; var sy = 0; var moved = false
        val touch = View.OnTouchListener { v, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    dx = e.rawX; dy = e.rawY; sx = lp.x; sy = lp.y; moved = false
                }
                MotionEvent.ACTION_MOVE -> {
                    val mx = (e.rawX - dx).toInt()
                    val my = (e.rawY - dy).toInt()
                    if (kotlin.math.abs(mx) > 8 || kotlin.math.abs(my) > 8) moved = true
                    lp.x = sx + mx; lp.y = sy + my
                    wm?.updateViewLayout(col, lp)
                }
                MotionEvent.ACTION_UP -> if (!moved) v.performClick()
            }
            true
        }
        fun button(label: String, onTap: () -> Unit): TextView = TextView(this).apply {
            text = label
            gravity = Gravity.CENTER
            setTextColor(0xFFFFFFFF.toInt())
            textSize = 11f
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(0xEE000000.toInt())
                setStroke((1 * density).toInt(), 0x99FFFFFF.toInt())
            }
            layoutParams = LinearLayout.LayoutParams(size, size).apply {
                bottomMargin = (6 * density).toInt()
            }
            setOnTouchListener(touch)
            setOnClickListener { onTap() }
        }
        col.addView(button("AI") { openApp("copilot") })
        val mock = button("GPS") { toggleMock() }
        col.addView(mock)
        dockMock = mock
        dock = col
        val w = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        wm = w
        w.addView(col, lp)
        ui.post(pollDock)
    }

    private fun hideDock() {
        ui.removeCallbacks(pollDock)
        try { dock?.let { wm?.removeView(it) } } catch (_: Exception) {}
        dock = null
        dockMock = null
    }

    private fun refreshDock() {
        val b = dockMock ?: return
        val on = MockLocationState.snapshot(this)["active"] == true
        b.text = if (on) "GPS\nON" else "GPS\nOFF"
        b.setTextColor(if (on) 0xFF66BB6A.toInt() else 0xFFBDBDBD.toInt())
    }

    /** Nyalakan/matikan lokasi tiruan. Nyala = titik terakhir yang dipakai. */
    private fun toggleMock() {
        val on = MockLocationState.snapshot(this)["active"] == true
        if (on) {
            startService(Intent(this, MockLocationService::class.java)
                .setAction(MockLocationService.ACTION_STOP))
        } else {
            val p = MockLocationState.lastPoint(this)
            if (p == null) {
                openApp("location") // belum pernah ada titik: pilih dulu di aplikasi
            } else {
                val i = Intent(this, MockLocationService::class.java)
                    .putExtra(MockLocationService.EXTRA_LAT, p.first)
                    .putExtra(MockLocationService.EXTRA_LNG, p.second)
                    .putExtra(MockLocationService.EXTRA_ACC, p.third) // Float: dibaca getFloatExtra
                try {
                    ContextCompat.startForegroundService(this, i)
                } catch (e: Exception) {
                    openApp("location")
                }
            }
        }
        ui.postDelayed({ refreshDock() }, 700)
    }

    /** Buka WRT di depan dan beri tahu Flutter aksi yang diminta. */
    private fun openApp(action: String) {
        val i = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(EXTRA_FLOAT_ACTION, action)
        try {
            startActivity(i)
        } catch (_: Exception) {}
    }

    override fun onDestroy() {
        hide()
        super.onDestroy()
    }

    companion object {
        const val ACTION_STOP = "com.frostbyte.wrt.STOP_OVERLAY"
        const val EXTRA_FLOAT_ACTION = "wrt_float_action"

        /** Hidupkan lagi panel bila pengguna memintanya tetapi service sudah mati. */
        fun ensureRunning(ctx: Context) {
            if (alive || !OverlayState.isWanted(ctx) || !Settings.canDrawOverlays(ctx)) return
            val i = Intent(ctx, OverlayService::class.java)
                .setAction(ACTION_UPDATE)
                .putExtra(EXTRA_LINES, "")
            try {
                ContextCompat.startForegroundService(ctx, i)
            } catch (_: Exception) {
                // Sistem menolak mulai dari latar belakang; akan dicoba lagi saat app dibuka.
            }
        }

        /** True hanya selama service ini benar-benar hidup di proses ini. */
        @Volatile var alive = false
        const val ACTION_UPDATE = "com.frostbyte.wrt.UPDATE_OVERLAY"
        const val EXTRA_LINES = "lines"
        private const val NOTIF_ID = 4102
        private const val CHANNEL_ID = "wrt_overlay"
    }
}

object OverlayState {
    private const val PREF = "wrt_overlay"
    fun setActive(ctx: Context, active: Boolean) {
        ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE)
            .edit().putBoolean("active", active).apply()
    }
    private const val K_WANTED = "wanted"

    /** Pengguna ingin panel tampil (tetap tersimpan walau proses dimatikan sistem). */
    fun setWanted(ctx: Context, v: Boolean) {
        ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE).edit().putBoolean(K_WANTED, v).apply()
    }
    fun isWanted(ctx: Context): Boolean =
        ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE).getBoolean(K_WANTED, false)

    // Flag tersimpan bisa basi bila proses dibunuh sistem (onDestroy tidak
    // dipanggil), jadi status "aktif" juga harus dibuktikan oleh service hidup.
    fun isActive(ctx: Context): Boolean =
        OverlayService.alive && ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE).getBoolean("active", false)
}
