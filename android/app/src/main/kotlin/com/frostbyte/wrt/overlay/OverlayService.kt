package com.frostbyte.wrt.overlay

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.animation.ValueAnimator
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.graphics.Typeface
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
import android.view.animation.DecelerateInterpolator
import android.view.animation.OvershootInterpolator
import android.view.animation.PathInterpolator
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.frostbyte.wrt.MainActivity
import com.frostbyte.wrt.NativeEvents
import com.frostbyte.wrt.R
import com.frostbyte.wrt.location.MockLocationState

/**
 * Kolom melayang WRT di luar aplikasi: satu jendela yang bisa dibuka dan ditutup (expand/collapse).
 *
 *  - Tertutup: kotak kecil W Engine (lambang "W") di tepi kanan layar, tepat di tengah tinggi layar, posisi tetap
 *    (tidak bisa diseret). Ketuk = kapsul "W ENGINE" di tempat yang sama, menampilkan nama perangkat (dari Setting
 *    profil), kekuatan jaringan, dan kecepatan unduh/unggah secara realtime. Ketuk kapsul = buka.
 *  - Terbuka: kapsul yang sama menjadi kepala kolom rinci (tetap hidup), di bawahnya daftar rincian (jaringan,
 *    sinyal, unduh, unggah, perangkat, lokasi tiruan, baris dari WRT), lalu tombol AICC, lalu "Pengaturan" dan
 *    "Tutup". Ketuk kepala, "Tutup", atau di luar kolom = tutup.
 *  - Tombol AICC (dulu jendela melayang tersendiri, kini di dalam kolom ini): logo AiC-C berputar. Tampil hanya
 *    di luar WRT dan hanya saat AI dinyalakan di Pengaturan WRT. Alur ketuk tetap: AICC → minta PIN (buat PIN
 *    bila belum ada) → kolom chat AICC beserta fungsinya (tugas cepat, model, riwayat, log, pengaturan). Saat
 *    AICC terbuka, tombol berubah jadi "Tutup AICC" (menutup dan mengunci). Tidak ada tombol atau tab Kopilot
 *    di luar WRT. Di dalam WRT tombol AICC disembunyikan, AI dibuka lewat orb AI di kanan layar WRT (AICC ada di
 *    sheet Kopilot-nya, tetap lewat PIN). Tidak ada saklar on/off di sini; on/off AI dan lokasi tiruan diatur
 *    dari Pengaturan WRT.
 *  - Pengaturan W-Enggine ada di tombol "Pengaturan" (satu halaman di dalam kolom): tema, efek partikel, ukuran kolom.
 *    Pengaturan WiFi/router punya halaman sendiri, "Pengaturan WiFi", tetap di dalam kolom (dibuka dari bagian WiFi di
 *    daftar atau dari halaman Pengaturan). Tidak ada pengaturan yang tersebar di daftar atau di dasar kolom.
 *  - Bagian "WiFi" di daftar hanya membaca: Lapis 1 dari HP sendiri ([WifiStatusReader], tiap detik), Lapis 2 dari
 *    router tanpa sandi ([RouterOpen], tiap ~5 detik). Menampilkan data tidak pernah meminta sandi.
 *  - Ukuran kolom terbuka bisa diatur seperti crop (Pengaturan › "Atur ukuran"): tarik sisi/sudut, tarik tengah untuk
 *    memindahkan. Ukurannya disimpan ([OverlayState.panelBox]); Reset mengembalikan ke ukuran awal.
 */
class OverlayService : Service() {
    private var wm: WindowManager? = null
    private var root: FrameLayout? = null
    private var rootLp: WindowManager.LayoutParams? = null
    private var column: LinearLayout? = null
    private var badge: WEngineView? = null
    private var body: LinearLayout? = null
    private var crop: CropFrameLayout? = null
    private var sampler: SignalSampler? = null
    private var expanded = false
    // Tertutup: kotak kecil di tepi kanan, posisi tetap. peek = kapsul W Engine tampil; ketuk kapsul = semua fitur.
    private var peek = false
    private var edgeTab: android.widget.ImageView? = null
    private var resizing = false

    /** True selama animasi tutup berjalan (kolom masih terbuka secara logika sampai animasinya selesai). */
    private var closing = false
    private var closer: ValueAnimator? = null
    private var lines: List<String> = emptyList()
    private var shownLines: List<String>? = null
    private var lastSnap: WEngineView.Snapshot? = null

    // Baris rincian (nilainya diperbarui di tempat tiap detik, jadi daftar tidak berkedip atau melompat).
    private var vNetwork: TextView? = null
    private var vSignal: TextView? = null
    private var vDevice: TextView? = null
    private var vMock: TextView? = null
    private var vWifi: TextView? = null
    private var vCpu: TextView? = null
    private var vGateway: TextView? = null
    private var vDns: TextView? = null
    private var vProxy: TextView? = null
    private var vLinux: TextView? = null
    private var vAndroid: TextView? = null
    // Kecepatan WiFi (router Huawei HiLink)
    private var vRouter: TextView? = null
    private var vRouterWifi: TextView? = null
    private var vRouterNet: TextView? = null
    private var vSpeedNote: TextView? = null
    private var speedBusy = false
    // Halaman router di dalam kolom (WebView bertema)
    private var routerPane: RouterWebPane? = null
    private var mapPane: NetMapPane? = null
    private var routerHolder: FrameLayout? = null
    private var mapHolder: FrameLayout? = null
    private var listScrollView: View? = null
    private var aiccPrevVisibility = View.VISIBLE
    // Halaman Pengaturan W-Enggine di dalam kolom: satu tombol untuk semua pengaturan (tema, partikel, ukuran, router)
    private var settingsHolder: FrameLayout? = null
    private var settingsView: ScrollView? = null
    private var settingsPill: TextView? = null
    private var settingsPrevAicc = View.VISIBLE
    // Halaman Pengaturan WiFi: terpisah dari Pengaturan umum, tetap di dalam kolom W-Enggine
    private var wifiPageHolder: FrameLayout? = null
    private var wifiPageView: ScrollView? = null
    private var wifiPrevAicc = View.VISIBLE
    private var vWifiNote: TextView? = null
    private var tuneBox: LinearLayout? = null
    // Bagian WiFi (baca-saja): Lapis 1 dari HP sendiri, Lapis 2 dari router tanpa sandi
    private var wifiReader: WifiStatusReader? = null
    private var lastWifi: WifiDetail? = null
    private var vWName: TextView? = null
    private var vWBand: TextView? = null
    private var vWChannel: TextView? = null
    private var vWLink: TextView? = null
    private var vWSignal: TextView? = null
    private var vWDevices: TextView? = null
    private var vWLte: TextView? = null
    private var vWData: TextView? = null
    private var vWIp: TextView? = null
    private var vWGateway: TextView? = null
    private var vWDns: TextView? = null
    private var vWFix: TextView? = null
    private var vWAdvice: TextView? = null
    private var routerLive: RouterLive? = null
    private var liveBusy = false
    private var liveAt = 0L
    private var liveScanAt = 0L
    private var liveRetryAt = 0L
    private var sys: SystemStatus? = null
    private var sparkDown: SparkView? = null
    private var sparkUp: SparkView? = null
    private var neutron: NeutronDrawable? = null
    private val downHist = RateHistory()
    private val upHist = RateHistory()
    private val power by lazy { getSystemService(Context.POWER_SERVICE) as android.os.PowerManager }
    private var extraBox: LinearLayout? = null

    // Tombol AICC di dalam kolom.
    private var aiccRow: LinearLayout? = null
    private var aiccIcon: AiccIconView? = null
    private var aiccTitle: TextView? = null
    private var aiccSub: TextView? = null

    /** Kotak kolom saat terbuka (piksel) dan kotak awal tarikan yang sedang berjalan. */
    private var panelBox: PanelBox? = null
    private var dragStart: PanelBox? = null

    private var aiDrawer: AiDrawer? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP_AGENTS) {
            // Tombol darurat di notifikasi: hentikan semua agen walau panel tertutup.
            AgentControl.stopAll()
            return START_STICKY
        }
        if (intent?.action == ACTION_STOP) {
            OverlayState.setWanted(this, false)
            hide()
            stopForegroundCompat()
            stopSelf()
            return START_NOT_STICKY
        }
        // Dijalankan sebagai foreground service agar overlay tidak dimatikan sistem
        // saat app di latar belakang. Wajib dipanggil cepat setelah startForegroundService().
        startFg()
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

    /** True selama pengukuran EME berjalan: layanan dinaikkan ke tipe lokasi ([FgsMode]). */
    private var locationMode = false
    private var tearingDown = false

    /** startForeground dengan tipe sesuai keadaan; selalu lewat sini supaya tipe tidak jatuh ke tipe manifest. */
    @android.annotation.SuppressLint("NewApi") // dipanggil dengan tipe hanya bila SDK >= 29 (lihat FgsMode.typeFor)
    private fun startFg() {
        val type = FgsMode.typeFor(Build.VERSION.SDK_INT, locationMode)
        if (type == null) startForeground(NOTIF_ID, buildNotification())
        else startForeground(NOTIF_ID, buildNotification(), type)
    }

    /**
     * Naikkan atau turunkan layanan ke tipe lokasi. Mengembalikan false bila sistem menolak
     * (mis. aplikasi dianggap di latar belakang); keadaan kembali seperti sebelumnya.
     */
    private fun setLocationMode(on: Boolean): Boolean {
        if (tearingDown) {
            locationMode = false // layanan sedang ditutup: jangan pasang ulang notifikasi
            return true
        }
        if (locationMode == on) return true
        val before = locationMode
        locationMode = on
        return try {
            startFg()
            true
        } catch (_: Exception) {
            locationMode = before
            try {
                startFg()
            } catch (_: Exception) {
            }
            false
        }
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
        val stopAgents = PendingIntent.getService(
            this, 12,
            Intent(this, OverlayService::class.java).setAction(ACTION_STOP_AGENTS), flags
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("WRT")
            .setContentText(FgsMode.notificationText(locationMode))
            .setSmallIcon(R.drawable.ic_stat_wrt)
            .setContentIntent(open)
            .addAction(0, "Tutup", stop)
            .addAction(0, "⏹ Hentikan AI", stopAgents)
            .setOngoing(true)
            .build()
    }

    /** Ringkasan jaringan untuk baris "Jaringan", mis. "Wi‑Fi · terhubung · ~100 Mbps↓". */
    private fun networkValue(): String {
        return try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val n = cm.activeNetwork ?: return "Tidak ada"
            val caps = cm.getNetworkCapabilities(n) ?: return "Tidak diketahui"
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
            parts.joinToString(" · ")
        } catch (e: Exception) {
            "Error"
        }
    }

    /** Nama perangkat dari Setting profil; bila belum diisi, nama model ponsel. */
    private fun deviceName(): String =
        OverlayState.deviceName(this).ifBlank { Build.MODEL?.trim().orEmpty().ifBlank { "Perangkat" } }

    // ---------- Kolom W Engine: kapsul (tertutup) ⇄ kolom rinci (terbuka) ----------

    private val ui = android.os.Handler(android.os.Looper.getMainLooper())

    /** Palet kapsul dan kolom rinci; berganti sesuai tema W-Enggine ([applyTheme]). */
    private var pal = OverlayTheme.DARK_ENGINE
    private val cPrimary: Int get() = pal.primary
    private val cMuted: Int get() = pal.muted

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()

    /** Berjalan tiap detik selama overlay hidup: sinyal realtime, tombol AICC, batas layar. */
    private val tick = object : Runnable {
        override fun run() {
            applyTheme()
            refreshBadge()
            refreshDock()
            reclampPanel()
            if (root != null) ui.postDelayed(this, 1000)
        }
    }

    private fun show() {
        val w = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        wm = w
        val mp = ViewGroup.LayoutParams.MATCH_PARENT
        val wc = ViewGroup.LayoutParams.WRAP_CONTENT

        // Kapsul W Engine. Ketuk = buka/tutup kolom. Bentuk dan isinya sama dengan sebelumnya.
        pal = OverlayTheme.engine(OverlayTheme.isDark(this), AiPrefs.accent(this))
        val b = WEngineView(this).apply {
            palette = pal
            layoutParams = LinearLayout.LayoutParams(wc, wc)
            setOnClickListener { setExpanded(!expanded) }
        }
        val bodyView = buildBody().apply { visibility = View.GONE }
        val tab = buildEdgeTab()
        edgeTab = tab
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(tab, LinearLayout.LayoutParams(dp(EdgeDock.SIZE_DP), dp(EdgeDock.SIZE_DP)))
            addView(b)
            addView(bodyView, LinearLayout.LayoutParams(mp, 0, 1f))
        }
        // Lapisan atur-ukuran ala crop; hanya tampil saat "Atur ukuran".
        val cf = CropFrameLayout(this).apply {
            visibility = View.GONE
            onDragStart = { _ -> dragStart = panelBox }
            onDrag = { h, dx, dy -> onCropDrag(h, dx, dy) }
            onDragEnd = { onCropEnd() }
            onReset = { resetBox() }
            onDone = { setResizing(false) }
        }
        val container = FrameLayout(this).apply {
            addView(col, FrameLayout.LayoutParams(wc, wc, Gravity.TOP or Gravity.CENTER_HORIZONTAL))
            addView(cf, FrameLayout.LayoutParams(mp, mp))
            // Ketuk di luar kolom yang terbuka = tutup (kecuali sedang mengatur ukuran).
            setOnTouchListener { _, e ->
                if (e.action == MotionEvent.ACTION_OUTSIDE && expanded && !resizing && !closing) setExpanded(false)
                else if (e.action == MotionEvent.ACTION_OUTSIDE && !expanded && peek) { peek = false; placeClosed() }
                false
            }
        }

        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH,
            PixelFormat.TRANSLUCENT
        ).apply {
            // Tertutup: tengah atas, tepat di bawah status bar (seperti sebelumnya).
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            x = 0
            y = dp(4)
        }

        root = container
        rootLp = lp
        column = col
        badge = b
        body = bodyView
        crop = cf
        sampler = SignalSampler(this)
        w.addView(container, lp)
        placeClosed()
        alive = true
        instance = this
        OverlayState.setActive(this, true)
        // Membuka profil AICC dari luar (requestOpenAicc): sama dengan mengetuk tombol AICC di kolom.
        openAiccRequest = {
            ui.post {
                if (AiPrefs.enabled(this)) {
                    setExpanded(false, animate = false)
                    openAiccMenu()
                }
            }
        }
        refreshDock()
        refreshBadge()
        ui.removeCallbacks(tick)
        ui.postDelayed(tick, 1000)
    }

    // ---- Kotak tepi ----

    /** Kotak kecil: latar kartu tema, bingkai oranye tema, lambang "W" berwarna tema. */
    private fun styleEdgeTab(v: android.widget.ImageView, p: OverlayTheme.EnginePalette) {
        v.background = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(EdgeDock.CORNER_DP).toFloat()
            setColor(p.card or 0xFF000000.toInt())
            setStroke(dp(2), p.orange)
        }
        // Hanya lambang "W": tulisan "Enggine" tidak terbaca di kotak sekecil ini. Cadangan: logo penuh.
        val mark = WEngineView.markFor(this, p)
        if (mark != null) v.setImageBitmap(mark)
        else v.setImageResource(com.frostbyte.wrt.R.drawable.w_engine_logo)
    }

    /** Posisi tetap di tepi kanan: hanya bisa diketuk, tidak bisa diseret. */
    private fun buildEdgeTab() = EdgeTabView(this).apply {
        scaleType = android.widget.ImageView.ScaleType.FIT_CENTER
        setPadding(dp(EdgeDock.PAD_DP), dp(EdgeDock.PAD_DP), dp(EdgeDock.PAD_DP), dp(EdgeDock.PAD_DP))
        contentDescription = "W Engine. Ketuk untuk menampilkan"
        styleEdgeTab(this, pal)
        setOnClickListener { peek = true; placeClosed() }
    }

    /** Keadaan tertutup: kotak di tepi kanan (posisi tetap), atau (peek) kapsul W Engine di tepi yang sama. */
    /** Buramkan layar di belakang selama kolom terbuka (Android 12+); selain itu warna solid. */
    private fun applyGlass(open: Boolean) {
        val lp = rootLp ?: return
        if (Build.VERSION.SDK_INT < 31) return
        val on = open && AiPrefs.blur(this) && wm?.isCrossWindowBlurEnabled == true
        val flag = WindowManager.LayoutParams.FLAG_BLUR_BEHIND
        lp.flags = if (on) lp.flags or flag else lp.flags and flag.inv()
        lp.blurBehindRadius = if (on) dp(18) else 0
    }

    private fun placeClosed() {
        val w = wm ?: return
        val r = root ?: return
        val lp = rootLp ?: return
        val col = column ?: return
        val wc = ViewGroup.LayoutParams.WRAP_CONTENT
        edgeTab?.visibility = if (peek) View.GONE else View.VISIBLE
        badge?.visibility = if (peek) View.VISIBLE else View.GONE
        val gravity = Gravity.TOP or Gravity.RIGHT
        col.layoutParams = FrameLayout.LayoutParams(wc, wc, gravity)
        lp.gravity = gravity
        lp.x = 0
        lp.y = EdgeDock.fixedY(ScreenMetrics.usable(this, w).second, dp(EdgeDock.SIZE_DP))
        lp.width = wc
        lp.height = wc
        applyGlass(false)
        try { w.updateViewLayout(r, lp) } catch (_: Exception) {}
    }

    /**
     * Pemisah antarbagian: garis tipis yang memudar di kedua ujung dengan sorot oranye di tengah.
     * Dipakai di daftar status (mis. antara WiFi dan Sistem) dan di halaman Pengaturan.
     */
    private fun sectionSeparator(top: Int = 8, bottom: Int = 4): View = View(this).apply {
        val accent = (pal.orange and 0x00FFFFFF) or (0xB0 shl 24)
        val soft = (pal.divider and 0x00FFFFFF) or (0x90 shl 24)
        background = GradientDrawable(
            GradientDrawable.Orientation.LEFT_RIGHT,
            intArrayOf(0x00000000, soft, accent, soft, 0x00000000)
        )
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(2)).apply {
            topMargin = dp(top)
            bottomMargin = dp(bottom)
        }
    }

    /** Isi kolom terbuka: daftar rincian, tombol AICC, lalu "Pengaturan" (semua pengaturan W-Enggine) dan "Tutup". */
    private var summaryBox: LinearLayout? = null
    private var sumName: TextView? = null
    private var sumMeta: TextView? = null
    private var sumDown: TextView? = null
    private var sumUp: TextView? = null

    /** Satuan kecepatan dibuat kecil supaya angkanya menonjol. */
    private fun rate(t: String): CharSequence = android.text.SpannableString(t).apply {
        val i = t.indexOf(' ')
        if (i > 0) setSpan(android.text.style.RelativeSizeSpan(0.6f), i, t.length, 0)
    }

    private fun buildSummary(): LinearLayout {
        fun text(size: Float, color: Int) = TextView(this).apply {
            textSize = size
            setTextColor(color)
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
            fontFeatureSettings = "tnum"
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        }
        val name = text(15f, cPrimary).also { sumName = it }
        val meta = text(12f, cMuted).also { sumMeta = it }
        val down = text(20f, pal.good).also { sumDown = it }
        val up = text(20f, pal.orange).also { sumUp = it }
        fun speed(label: String, v: TextView, spark: SparkView?) = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, 0, dp(10), 0)
            addView(text(12f, cMuted).apply { text = label })
            addView(v)
            if (spark != null) addView(spark, LinearLayout.LayoutParams(-1, dp(22)))
        }
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12), dp(10), dp(12), dp(10))
            background = GradientDrawable().apply {
                cornerRadius = dp(CONTROL_RADIUS_DP).toFloat()
                setColor(pal.pillFill)
                setStroke(dp(1), pal.pillStroke)
            }
            setOnLongClickListener {
                performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS)
                copyRow("Kecepatan", "Unduh ${down.text}, unggah ${up.text}")
                true
            }
            addView(name)
            addView(meta)
            addView(LinearLayout(context).apply {
                addView(speed("↓ Unduh", down, sparkDown), LinearLayout.LayoutParams(0, -2, 1f))
                addView(speed("↑ Unggah", up, sparkUp), LinearLayout.LayoutParams(0, -2, 1f))
            }, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(6) })
            summaryBox = this
        }
    }

    private fun buildBody(): LinearLayout {
        val mp = ViewGroup.LayoutParams.MATCH_PARENT
        val wc = ViewGroup.LayoutParams.WRAP_CONTENT
        val bold = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        val medium = Typeface.create("sans-serif-medium", Typeface.NORMAL)

        fun divider() = View(this).apply {
            setBackgroundColor(pal.divider)
            layoutParams = LinearLayout.LayoutParams(mp, 1).apply { leftMargin = dp(12); rightMargin = dp(12) }
        }

        // Daftar rincian (bisa digulir bila kolom dipendekkan).
        val rows = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), dp(6), dp(14), dp(6))
            setBackgroundColor((pal.bgBottom and 0xFFFFFF) or 0x99000000.toInt())
        }
        var target: LinearLayout = rows
        fun row(label: String, spark: SparkView? = null): TextView {
            val line = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                minimumHeight = dp(30)
            }
            line.addView(TextView(this).apply {
                text = label
                setTextColor(cMuted)
                textSize = 12f
            }, LinearLayout.LayoutParams(wc, wc))
            if (spark != null) line.addView(spark, LinearLayout.LayoutParams(dp(64), dp(20)).apply { leftMargin = dp(10) })
            val v = TextView(this).apply {
                setTextColor(cPrimary)
                textSize = 13.5f
                gravity = Gravity.END
                typeface = medium
                fontFeatureSettings = "tnum"
                maxLines = 2
                ellipsize = android.text.TextUtils.TruncateAt.END
            }
            line.addView(v, LinearLayout.LayoutParams(0, wc, 1f).apply { leftMargin = dp(12) })
            // Ketuk lama = salin nilai baris ini.
            line.setOnLongClickListener {
                copyRow(label, v.text.toString())
                line.performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS)
                true
            }
            target.addView(line, LinearLayout.LayoutParams(mp, wc))
            return v
        }

        // Bagian yang bisa dilipat; status lipat disimpan (AiPrefs.collapsedSections).
        fun section(id: String, title: String): LinearLayout {
            val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
            val arrow = TextView(this).apply {
                setTextColor(cMuted)
                textSize = 12f
            }
            val head = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                minimumHeight = dp(40)
                isClickable = true
            }
            head.addView(TextView(this).apply {
                text = title
                setTextColor(pal.orange)
                textSize = 13f
                typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            }, LinearLayout.LayoutParams(0, wc, 1f))
            head.addView(arrow, LinearLayout.LayoutParams(wc, wc))
            fun render(collapsed: Boolean) {
                box.visibility = if (collapsed) View.GONE else View.VISIBLE
                arrow.text = "▾"
                val angle = if (collapsed) -90f else 0f
                if (head.isShown && !MotionPref.reduced(this)) arrow.animate().rotation(angle).setDuration(180).start()
                else arrow.rotation = angle
                head.contentDescription = "Bagian $title, " + (if (collapsed) "dilipat. Ketuk untuk membuka" else "terbuka. Ketuk untuk melipat")
            }
            render(Sections.isCollapsed(AiPrefs.collapsedSections(this), id))
            head.ripple(pal.pillStroke)
            head.tap {
                if (!MotionPref.reduced(this)) android.transition.TransitionManager.beginDelayedTransition(
                    rows, android.transition.AutoTransition().setDuration(180))
                val csv = Sections.toggle(AiPrefs.collapsedSections(this), id)
                AiPrefs.setCollapsedSections(this, csv)
                render(Sections.isCollapsed(csv, id))
            }
            if (rows.childCount > 0) rows.addView(sectionSeparator())
            rows.addView(head, LinearLayout.LayoutParams(mp, wc))
            rows.addView(box, LinearLayout.LayoutParams(mp, wc))
            return box
        }
        sparkDown = SparkView(this, pal.good)
        sparkUp = SparkView(this, pal.orange)

        // Pintu masuk peta jaringan (Engine Mapping Edge) di baris paling atas kolom.
        rows.addView(mapEntryCard(), LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(6) })
        rows.addView(TextView(this).apply {
            setTextColor(cMuted)
            textSize = 11.5f
            setLineSpacing(dp(2).toFloat(), 1f)
            text = MAP_NOTE
        }, LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(8); bottomMargin = dp(6); leftMargin = dp(2); rightMargin = dp(2) })

        target = section(Sections.NET, "Jaringan")
        vNetwork = row("Jenis")
        vWifi = row("Wi‑Fi")
        vSignal = row("Sinyal")

        target = section(Sections.WIFI, "WiFi")
        vWName = row("Nama")
        vWBand = row("Pita")
        vWChannel = row("Kanal")
        vWLink = row("Kecepatan tautan")
        vWSignal = row("Sinyal")
        vWIp = row("Alamat IP")
        vWGateway = row("Gateway")
        vWDns = row("DNS")
        vWDevices = row("Klien WiFi")
        vWLte = row("4G router")
        vWData = row("Data router")
        val advice = TextView(this).apply {
            setTextColor(pal.amber)
            textSize = 11f
            visibility = View.GONE
        }
        vWAdvice = advice
        target.addView(advice, LinearLayout.LayoutParams(wc, wc).apply { topMargin = dp(4) })
        // Tombol perbaikan nama tersembunyi; hanya tampak bila sebabnya Lokasi (lihat WifiFix).
        val fix = speedPill("Izinkan Lokasi", "Perbaiki nama WiFi tersembunyi") { fixWifiName() }.apply { visibility = View.GONE }
        vWFix = fix
        target.addView(fix, LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(6) })
        target.addView(TextView(this).apply {
            setTextColor(cMuted)
            textSize = 12f
            text = WIFI_NOTE
        }, LinearLayout.LayoutParams(wc, wc).apply { topMargin = dp(4) })
        target.addView(
            speedPill("Pengaturan WiFi", "Buka pengaturan WiFi di dalam W Engine") { openWifiPage() },
            LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(6) }
        )

        target = section(Sections.SERVER, "Server")
        vGateway = row("Gateway")
        vDns = row("Server DNS")
        vProxy = row("Server proxy")

        target = section(Sections.SPEED, "Kecepatan WiFi")
        vRouter = row("Router")
        vRouterWifi = row("WiFi router")
        vRouterNet = row("Mode jaringan")
        val note = TextView(this).apply {
            setTextColor(cMuted)
            textSize = 12f
            text = SPEED_NOTE
        }
        vSpeedNote = note
        target.addView(note, LinearLayout.LayoutParams(wc, wc).apply { topMargin = dp(4) })

        target = section(Sections.SYSTEM, "Sistem")
        vDevice = row("HP")
        vCpu = row("CPU")
        vLinux = row("Linux")
        vAndroid = row("Android")
        vMock = row("Lokasi tiruan")

        // Baris tambahan dari WRT (tidak dilipat).
        target = rows
        val extra = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        extraBox = extra
        rows.addView(extra, LinearLayout.LayoutParams(mp, wc))

        val scroll = ScrollView(this).apply {
            isVerticalScrollBarEnabled = false
            overScrollMode = View.OVER_SCROLL_NEVER
            addView(rows, ViewGroup.LayoutParams(mp, wc))
            // Latar animasi atom/neutron. Hanya berjalan selama daftar tampak; diam bila "Hapus animasi" Android aktif.
            val nd = NeutronDrawable(resources.displayMetrics.density, pal, particleProfile())
            neutron = nd
            background = nd
            addOnAttachStateChangeListener(object : View.OnAttachStateChangeListener {
                override fun onViewAttachedToWindow(v: View) { if (v.isShown) nd.start() }
                override fun onViewDetachedFromWindow(v: View) { nd.stop() }
            })
        }

        // Tombol AICC: logo AiC-C berputar + keterangan. Ketuk = alur AICC (PIN → chat), atau tutup bila terbuka.
        val icon = AiccIconView(this).apply {
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        val title = TextView(this).apply {
            setTextColor(cPrimary)
            textSize = 12.5f
            typeface = bold
        }
        val sub = TextView(this).apply {
            setTextColor(cMuted)
            textSize = 12f
        }
        val texts = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(title, LinearLayout.LayoutParams(wc, wc))
            addView(sub, LinearLayout.LayoutParams(wc, wc))
        }
        val aicc = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(10), dp(8), dp(12), dp(8))
            background = GradientDrawable().apply {
                cornerRadius = dp(14).toFloat()
                setColor(pal.aiccFill)
                setStroke(dp(1), pal.aiccStroke)
            }
            isClickable = true
            addView(icon, LinearLayout.LayoutParams(dp(104), dp(36)))
            addView(texts, LinearLayout.LayoutParams(0, wc, 1f).apply { leftMargin = dp(12) })
            ripple(pal.aiccStroke)
            tap { onAiTap() }
            setOnTouchListener { v, e ->
                when (e.action) {
                    MotionEvent.ACTION_DOWN -> pressDock(v, true)
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> pressDock(v, false)
                }
                false
            }
        }
        aiccRow = aicc
        aiccIcon = icon
        aiccTitle = title
        aiccSub = sub

        // Baris bawah: atur ukuran (kiri), tutup (kanan). Sentuh minimal 44 dp.
        fun pill(label: String, onClick: () -> Unit) = TextView(this).apply {
            text = label
            textSize = 12.5f
            gravity = Gravity.CENTER
            setTextColor(cPrimary)
            setPadding(dp(16), 0, dp(16), 0)
            minHeight = dp(44)
            background = GradientDrawable().apply {
                cornerRadius = dp(CONTROL_RADIUS_DP).toFloat()
                setColor(pal.pillFill)
                setStroke(dp(1), pal.pillStroke)
            }
            isClickable = true
            ripple(pal.pillStroke)
        tap(onClick)
        }
        val footer = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(4), dp(12), dp(8))
            val sp = pill("Pengaturan") { toggleSettings() }
            settingsPill = sp
            addView(sp, LinearLayout.LayoutParams(wc, wc))
            addView(View(this@OverlayService), LinearLayout.LayoutParams(0, 1, 1f))
            addView(pill("Tutup") { setExpanded(false) }, LinearLayout.LayoutParams(wc, wc))
        }

        // Tempat halaman router (tersembunyi sampai dibuka). Disisipkan SETELAH daftar, jadi daftar tetap anak ke-1.
        val rHolder = FrameLayout(this).apply { visibility = View.GONE }
        routerHolder = rHolder
        listScrollView = scroll
        // Tempat halaman Pengaturan (tersembunyi sampai dibuka); juga SETELAH daftar.
        val sHolder = FrameLayout(this).apply { visibility = View.GONE }
        settingsHolder = sHolder
        // Tempat halaman Pengaturan WiFi (terpisah dari Pengaturan umum); juga SETELAH daftar.
        val wHolder = FrameLayout(this).apply { visibility = View.GONE }
        wifiPageHolder = wHolder
        // Tempat peta jaringan RF Atlas (tersembunyi sampai dibuka); juga SETELAH daftar.
        val mHolder = FrameLayout(this).apply { visibility = View.GONE }
        mapHolder = mHolder
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(divider())
            addView(buildSummary(), LinearLayout.LayoutParams(mp, wc).apply { setMargins(dp(12), dp(8), dp(12), 0) })
            addView(scroll, LinearLayout.LayoutParams(mp, 0, 1f))
            addView(rHolder, LinearLayout.LayoutParams(mp, 0, 1f))
            addView(sHolder, LinearLayout.LayoutParams(mp, 0, 1f))
            addView(wHolder, LinearLayout.LayoutParams(mp, 0, 1f))
            addView(mHolder, LinearLayout.LayoutParams(mp, 0, 1f))
            addView(divider())
            addView(aicc, LinearLayout.LayoutParams(mp, wc).apply { setMargins(dp(12), dp(8), dp(12), dp(2)) })
            addView(footer, LinearLayout.LayoutParams(mp, wc))
        }
    }

    /**
     * Baris pilihan sebaris (segmen) di kolom W-Enggine: judul, tombol per mode, dan keterangan mode aktif.
     * Pilihan aktif berwarna oranye tua; mengetuk langsung menerapkannya.
     */
    private fun buildChoiceRow(
        title: String, modes: List<String>, current: String,
        label: (String) -> String, describe: (String) -> String, onPick: (String) -> Unit,
    ): LinearLayout {
        val mp = ViewGroup.LayoutParams.MATCH_PARENT
        val wc = ViewGroup.LayoutParams.WRAP_CONTENT
        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        box.addView(TextView(this).apply {
            text = title
            setTextColor(cMuted)
            textSize = 12f
        }, LinearLayout.LayoutParams(wc, wc))
        val seg = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        for (m in modes) {
            val on = m == current
            val name = label(m)
            seg.addView(TextView(this).apply {
                text = name
                textSize = 11f
                maxLines = 1
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
                gravity = Gravity.CENTER
                minHeight = dp(44)
                setPadding(dp(2), 0, dp(2), 0)
                setTextColor(if (on) OverlayTheme.SELECTED_TEXT else cPrimary)
                contentDescription = "$title $name" + if (on) ", dipilih" else ""
                background = GradientDrawable().apply {
                    cornerRadius = dp(14).toFloat()
                    setColor(if (on) OverlayTheme.accentFill(AiPrefs.accent(this@OverlayService)) else pal.pillFill)
                    setStroke(dp(1), if (on) OverlayTheme.accentFill(AiPrefs.accent(this@OverlayService)) else pal.pillStroke)
                }
                isClickable = true
                ripple(pal.pillStroke)
                tap { onPick(m) }
            }, LinearLayout.LayoutParams(0, wc, 1f).apply { setMargins(dp(2), dp(4), dp(2), 0) })
        }
        box.addView(seg, LinearLayout.LayoutParams(mp, wc))
        box.addView(TextView(this).apply {
            text = describe(current)
            setTextColor(cMuted)
            textSize = 12f
        }, LinearLayout.LayoutParams(wc, wc).apply { topMargin = dp(4) })
        return box
    }

    /** Tema (tanpa PIN, tanpa menyalakan AICC): Ikut WRT / Sistem / Gelap / Terang. */
    private fun buildThemeRow(): LinearLayout = buildChoiceRow(
        "Tema", OverlayTheme.MODES, AiPrefs.overlayTheme(this),
        { OverlayTheme.label(it) }, { OverlayTheme.describe(it) }, { chooseTheme(it) },
    )

    /** Efek partikel di latar kolom: Mati / Hemat / Penuh. */
    private fun buildParticleRow(): LinearLayout = buildChoiceRow(
        "Efek partikel", ParticleMode.MODES, AiPrefs.particleMode(this),
        { ParticleMode.label(it) }, { ParticleMode.describe(it) }, { chooseParticles(it) },
    )

    private fun chooseParticles(mode: String) {
        if (mode == AiPrefs.particleMode(this)) return
        AiPrefs.setParticleMode(this, mode)
        applyTheme(force = true)
    }

    // ---- Pengaturan W-Enggine (satu tombol, satu halaman) ----

    /** Tombol "Pengaturan" di dasar kolom: buka halaman pengaturan, atau kembali ke daftar bila sudah terbuka. */
    private fun toggleSettings() {
        when {
            wifiPageView != null -> closeWifiPage()
            settingsView != null -> closeSettingsView()
            else -> openSettingsView()
        }
    }

    /**
     * Halaman pengaturan: SEMUA pengaturan W-Enggine di satu tempat, tidak lagi tersebar.
     * Tampilan (tema, efek partikel) dan ukuran kolom. Pengaturan WiFi/router punya halaman sendiri
     * ([buildWifiPageView]) yang dibuka dari sini atau dari bagian WiFi di daftar.
     */
    private fun buildSettingsView(): ScrollView {
        val mp = ViewGroup.LayoutParams.MATCH_PARENT
        val wc = ViewGroup.LayoutParams.WRAP_CONTENT
        val bold = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), dp(8), dp(14), dp(10))
        }
        fun card(icon: String, title: String): LinearLayout {
            val c = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(12), dp(8), dp(12), dp(12))
                background = GradientDrawable().apply {
                    cornerRadius = dp(CONTROL_RADIUS_DP).toFloat()
                    setColor(pal.pillFill)
                }
            }
            c.addView(TextView(this).apply {
                text = android.text.SpannableString("$icon  $title").apply {
                    setSpan(android.text.style.ForegroundColorSpan(pal.orange), 0, icon.length, 0)
                }
                setTextColor(cPrimary)
                textSize = 13f
                typeface = bold
                minHeight = dp(32)
                gravity = Gravity.CENTER_VERTICAL
            })
            box.addView(c, LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(10) })
            return c
        }
        box.addView(TextView(this).apply {
            text = "Pengaturan W Engine"
            setTextColor(cPrimary)
            textSize = 14f
            typeface = bold
            contentDescription = "Pengaturan W Engine. Semua pengaturan ada di halaman ini"
        }, LinearLayout.LayoutParams(wc, wc))

        val look = card("◐", "Tampilan")
        look.addView(buildThemeRow(), LinearLayout.LayoutParams(mp, wc))
        look.addView(buildChoiceRow(
            "Warna aksen", OverlayTheme.ACCENTS, AiPrefs.accent(this),
            { OverlayTheme.accentLabel(it) }, { "Dipakai di judul, bingkai, dan pilihan aktif." },
        ) { AiPrefs.setAccent(this, it); applyTheme(force = true) },
            LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(10) })
        look.addView(buildParticleRow(), LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(10) })

        if (Build.VERSION.SDK_INT >= 31) look.addView(buildChoiceRow(
            "Kaca buram", listOf("on", "off"), if (AiPrefs.blur(this)) "on" else "off",
            { if (it == "on") "Nyala" else "Mati" },
            {
                if (wm?.isCrossWindowBlurEnabled == false) "Sedang dimatikan sistem, misalnya karena hemat daya."
                else "Memburamkan layar di belakang kolom."
            },
        ) {
            AiPrefs.setBlur(this, it == "on")
            applyGlass(true)
            rootLp?.let { lp -> root?.let { r -> wm?.updateViewLayout(r, lp) } }
            applyTheme(force = true)
        }, LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(10) })

        card("⤢", "Ukuran kolom").addView(
            speedPill("Atur ukuran", "Atur ukuran kolom W Engine dengan menyeret tepinya") {
                closeSettingsView()
                setResizing(true)
            },
            LinearLayout.LayoutParams(mp, wc))

        card("≋", "WiFi").addView(
            speedPill("Pengaturan WiFi", "Buka pengaturan WiFi dan router, halaman terpisah di dalam W Engine") { openWifiPage() },
            LinearLayout.LayoutParams(mp, wc))

        return ScrollView(this).apply {
            isVerticalScrollBarEnabled = false
            overScrollMode = View.OVER_SCROLL_NEVER
            addView(box, ViewGroup.LayoutParams(mp, wc))
        }
    }

    /** Tampilkan halaman pengaturan menggantikan daftar status. [keepY]: posisi gulir yang dipulihkan (saat tema berganti). */
    private fun openSettingsView(keepY: Int = 0) {
        if (settingsView != null) return
        val holder = settingsHolder ?: return
        closeWifiPage()
        closeRouterView()
        val sv = buildSettingsView()
        settingsView = sv
        holder.removeAllViews()
        holder.addView(sv, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        listScrollView?.visibility = View.GONE; summaryBox?.visibility = View.GONE
        settingsPrevAicc = aiccRow?.visibility ?: View.VISIBLE
        aiccRow?.visibility = View.GONE
        holder.visibility = View.VISIBLE
        settingsPill?.apply {
            text = "Kembali"
            contentDescription = "Kembali ke daftar status"
        }
        if (keepY > 0) sv.post { sv.scrollTo(0, keepY) }
    }

    /** Tutup halaman pengaturan (dan halaman router bila dibuka dari sana); daftar status tampil lagi. */
    private fun closeSettingsView() {
        if (settingsView == null) return
        closeRouterView()
        settingsHolder?.apply { removeAllViews(); visibility = View.GONE }
        settingsView = null
        listScrollView?.visibility = View.VISIBLE; summaryBox?.visibility = View.VISIBLE
        aiccRow?.visibility = settingsPrevAicc
        settingsPill?.apply {
            text = "Pengaturan"
            contentDescription = "Buka pengaturan W Engine"
        }
    }

    // ---- Pengaturan WiFi (halaman terpisah, tetap di dalam W-Enggine) ----

    /**
     * Halaman khusus WiFi/router: Periksa, Percepat WiFi, 4G saja, Otomatis, Kembalikan, dan halaman router.
     * Terpisah dari Pengaturan umum (tema, partikel, ukuran). Hanya halaman ini yang mengubah router.
     */
    private fun buildWifiPageView(): ScrollView {
        val mp = ViewGroup.LayoutParams.MATCH_PARENT
        val wc = ViewGroup.LayoutParams.WRAP_CONTENT
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), dp(8), dp(14), dp(10))
        }
        box.addView(TextView(this).apply {
            text = "Pengaturan WiFi"
            setTextColor(cPrimary)
            textSize = 14f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            contentDescription = "Pengaturan WiFi. Halaman ini mengubah router"
        }, LinearLayout.LayoutParams(wc, wc))
        box.addView(TextView(this).apply {
            text = WIFI_PAGE_INFO
            setTextColor(cMuted)
            textSize = 12f
        }, LinearLayout.LayoutParams(wc, wc).apply { topMargin = dp(4) })
        box.addView(buildSpeedButtons(), LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(6) })
        val note = TextView(this).apply {
            setTextColor(cMuted)
            textSize = 12f
            text = vSpeedNote?.text ?: SPEED_NOTE
        }
        vWifiNote = note
        box.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            fun add(v: TextView) = addView(v, LinearLayout.LayoutParams(0, wc, 1f).apply { setMargins(dp(2), dp(4), dp(2), 0) })
            add(speedPill("Atur kanal & daya", "Ubah kanal, lebar, daya, dan mode WiFi") { withPassword { showTune() } })
            add(speedPill("Daftar perangkat", "Lihat perangkat yang terhubung") { withPassword { showDevices() } })
        }, LinearLayout.LayoutParams(mp, wc))
        box.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            addView(
                speedPill("QoS router", "Periksa dan atur QoS router (SQM pada OpenWrt)") { withQosPassword { showQos() } },
                LinearLayout.LayoutParams(0, wc, 1f).apply { setMargins(dp(2), dp(4), dp(2), 0) },
            )
        }, LinearLayout.LayoutParams(mp, wc))
        val tune = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        tuneBox = tune
        box.addView(tune, LinearLayout.LayoutParams(mp, wc))
        box.addView(note, LinearLayout.LayoutParams(wc, wc).apply { topMargin = dp(4) })
        return ScrollView(this).apply {
            isVerticalScrollBarEnabled = false
            overScrollMode = View.OVER_SCROLL_NEVER
            addView(box, ViewGroup.LayoutParams(mp, wc))
        }
    }

    /** Buka halaman Pengaturan WiFi menggantikan daftar status (dan Pengaturan umum bila sedang terbuka). */
    private fun openWifiPage() {
        if (wifiPageView != null) return
        val holder = wifiPageHolder ?: return
        closeSettingsView()
        closeRouterView()
        val wv = buildWifiPageView()
        wifiPageView = wv
        holder.removeAllViews()
        holder.addView(wv, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        listScrollView?.visibility = View.GONE; summaryBox?.visibility = View.GONE
        wifiPrevAicc = aiccRow?.visibility ?: View.VISIBLE
        aiccRow?.visibility = View.GONE
        holder.visibility = View.VISIBLE
        settingsPill?.apply {
            text = "Kembali"
            contentDescription = "Kembali ke daftar status"
        }
    }

    /** Tutup halaman Pengaturan WiFi (dan halaman router bila dibuka dari sana); daftar status tampil lagi. */
    private fun closeWifiPage() {
        if (wifiPageView == null) return
        closeRouterView()
        clearTune()
        tuneBox = null
        wifiPageHolder?.apply { removeAllViews(); visibility = View.GONE }
        wifiPageView = null
        vWifiNote = null
        listScrollView?.visibility = View.VISIBLE; summaryBox?.visibility = View.VISIBLE
        aiccRow?.visibility = wifiPrevAicc
        settingsPill?.apply {
            text = "Pengaturan"
            contentDescription = "Buka pengaturan W Engine"
        }
    }

    // ---- Bagian WiFi di daftar: Lapis 1 (HP) tiap detik, Lapis 2 (router, tanpa sandi) tiap ~5 detik ----

    /**
     * Isi bagian WiFi. Hanya membaca bila barisnya benar-benar tampak (bagian tidak dilipat dan tidak ada halaman
     * lain yang menutupi daftar), jadi tidak memakai baterai saat tidak dilihat.
     */
    private fun refreshWifi() {
        val nameView = vWName ?: return
        if (!nameView.isShown && sumName?.isShown != true) return
        val reader = wifiReader ?: WifiStatusReader(this).also { wifiReader = it }
        val d = reader.read()
        lastWifi = d
        nameView.apply {
            text = WifiRows.name(d)
            // Nama disembunyikan Android: kuning, supaya terlihat bahwa Lokasi perlu diizinkan/dinyalakan.
            setTextColor(StatusTone.color(if (d.onWifi && d.ssid == null) Tone.WARN else Tone.NORMAL, pal))
        }
        vWBand?.text = WifiRows.band(d)
        sumName?.text = if (d.onWifi) WifiRows.name(d) else "Tidak tersambung WiFi"
        vWChannel?.text = WifiRows.channel(d)
        vWLink?.text = WifiRows.link(d)
        vWSignal?.apply {
            text = WifiRows.signal(d)
            setTextColor(StatusTone.color(if (d.onWifi) WifiFmt.tone(d.rssi) else Tone.NORMAL, pal))
        }
        vWIp?.text = WifiRows.ip(d)
        vWGateway?.text = WifiRows.gateway(d)
        vWDns?.text = WifiRows.dns(d)
        val fix = WifiFix.of(d)
        vWFix?.apply {
            if (fix != null) {
                text = fix.label
                contentDescription = fix.desc
                visibility = View.VISIBLE
            } else {
                visibility = View.GONE
            }
        }
        val tip = WifiAdvice.pick(d, reader.neighbors, if (d.onWifi) routerLive else null)
        vWAdvice?.apply {
            text = tip ?: ""
            visibility = if (tip != null) View.VISIBLE else View.GONE
        }
        if (d.onWifi) pollRouterIfDue(d) else routerLive = null
        renderLive(d.onWifi)
    }

    /** Buka layar pengaturan yang memperbaiki nama WiFi tersembunyi (izin Lokasi WRT atau Lokasi HP). */
    private fun fixWifiName() {
        val i = when (WifiFix.of(lastWifi)) {
            WifiFix.ALLOW_LOCATION ->
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.parse("package:$packageName"))
            WifiFix.TURN_ON_LOCATION -> Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
            null -> return
        }.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            startActivity(i)
        } catch (_: Exception) {}
    }

    private fun renderLive(onWifi: Boolean) {
        val l = if (onWifi) routerLive else null
        vWDevices?.text = RouterRows.devices(l)
        vWLte?.apply {
            text = RouterRows.lte(l)
            setTextColor(StatusTone.color(RouterRows.lteTone(l), pal))
        }
        vWData?.text = RouterRows.data(l)
        sumMeta?.text = listOfNotNull(
            lastWifi?.takeIf { it.onWifi }?.let { WifiRows.band(it) },
            l?.devices?.let { RouterRows.devices(l) },
        ).joinToString(", ")
        sumMeta?.visibility = if (sumMeta?.text.isNullOrEmpty()) View.GONE else View.VISIBLE
    }

    /** Tanya router (tanpa sandi) paling sering tiap [LIVE_EVERY_MS], satu permintaan sekaligus, di thread latar. */
    private fun pollRouterIfDue(d: WifiDetail) {
        if (liveBusy || !alive) return
        try { if (!power.isInteractive) return } catch (_: Exception) { }     // layar mati: jangan bangunkan jaringan
        val now = android.os.SystemClock.elapsedRealtime()
        if (now - liveAt < LIVE_EVERY_MS) return
        liveAt = now
        val scanDue = now - liveScanAt >= SCAN_EVERY_MS
        val retry = now - liveRetryAt >= RETRY_LOCKED_MS
        val prev = routerLive
        val appCtx = applicationContext
        liveBusy = true
        Thread {
            val r = try {
                RouterOpen.poll(appCtx, d.gateway, d.ip, d.prefix, prev, scanDue, retry)
            } catch (_: Exception) {
                null
            }
            ui.post {
                liveBusy = false
                if (!alive || r == null) return@post
                if (scanDue && r.devicesApprox) liveScanAt = android.os.SystemClock.elapsedRealtime()
                if (retry) liveRetryAt = android.os.SystemClock.elapsedRealtime()
                routerLive = r
                renderLive(lastWifi?.onWifi == true)
            }
        }.start()
    }

    // ---- Kecepatan WiFi ----

    /**
     * Kartu pintu masuk ke Engine Mapping Edge (peta jaringan RF Atlas): lencana EME, judul, keterangan, dan panah.
     * Gaya mengikuti kartu dan judul bagian yang sudah ada di kolom.
     */
    private fun mapEntryCard(): LinearLayout {
        val wc = ViewGroup.LayoutParams.WRAP_CONTENT
        return LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(10), dp(12), dp(10))
            isClickable = true
            isFocusable = true
            contentDescription = "Buka EME, Engine Mapping Edge: peta jaringan 3D, arah dan posisi sinyal WiFi"
            background = GradientDrawable().apply {
                cornerRadius = dp(14).toFloat()
                setColor(pal.card)
                setStroke(dp(1), pal.cardStroke)
            }
            setOnClickListener { openMapView() }
            // Logo EME (Signal Finder System) di atas lencana gelap; lebar mengikuti rasio logo.
            addView(emeLogoView(this@OverlayService, 44), LinearLayout.LayoutParams(dp(72), dp(44)))
            val textCol = LinearLayout(this@OverlayService).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(12), 0, dp(8), 0)
            }
            textCol.addView(TextView(this@OverlayService).apply {
                text = "Engine Mapping Edge"
                setTextColor(pal.primary)
                textSize = 14f
                typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            })
            textCol.addView(TextView(this@OverlayService).apply {
                text = "Peta 3D · arah & posisi sinyal WiFi"
                setTextColor(pal.muted)
                textSize = 12f
            })
            addView(textCol, LinearLayout.LayoutParams(0, wc, 1f))
            addView(TextView(this@OverlayService).apply {
                text = "›"
                setTextColor(pal.orange)
                textSize = 22f
            }, LinearLayout.LayoutParams(wc, wc))
        }
    }

    private fun speedPill(label: String, desc: String, onClick: () -> Unit) = TextView(this).apply {
        text = label
        textSize = 11f
        maxLines = 1
        typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        gravity = Gravity.CENTER
        minHeight = dp(44)
        setPadding(dp(4), 0, dp(4), 0)
        setTextColor(cPrimary)
        contentDescription = desc
        background = GradientDrawable().apply {
            cornerRadius = dp(14).toFloat()
            setColor(pal.pillFill)
            setStroke(dp(1), pal.pillStroke)
        }
        isClickable = true
        ripple(pal.pillStroke)
        tap(onClick)
    }

    /** Dua baris tombol: [Periksa | Percepat WiFi] dan [4G saja | Otomatis | Kembalikan]. */
    private fun buildSpeedButtons(): LinearLayout {
        val mp = ViewGroup.LayoutParams.MATCH_PARENT
        val wc = ViewGroup.LayoutParams.WRAP_CONTENT
        fun line(vararg pills: TextView) = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            for (v in pills) addView(v, LinearLayout.LayoutParams(0, wc, 1f).apply { setMargins(dp(2), dp(4), dp(2), 0) })
        }
        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        box.addView(line(
            speedPill("Periksa", "Periksa router") { runSpeed("Memeriksa router") { refreshRouterNow() } },
            speedPill("Percepat WiFi", "Percepat WiFi: daya penuh, mode cepat, kanal otomatis") {
                runSpeed("Mempercepat WiFi") { RouterWifi.boostWifi(this) }
            },
        ), LinearLayout.LayoutParams(mp, wc))
        box.addView(line(
            speedPill("4G saja", "Kunci router ke jaringan 4G") {
                runSpeed("Mengunci 4G") { RouterWifi.setNetMode(this, lteOnly = true) }
            },
            speedPill("Otomatis", "Kembalikan mode jaringan ke otomatis") {
                runSpeed("Mengatur otomatis") { RouterWifi.setNetMode(this, lteOnly = false) }
            },
            speedPill("Kembalikan", "Kembalikan pengaturan router ke nilai semula") {
                runSpeed("Mengembalikan") { RouterWifi.restore(this) }
            },
        ), LinearLayout.LayoutParams(mp, wc))
        box.addView(line(
            speedPill("Buka halaman router", "Buka halaman pengaturan router di dalam W Engine") { openRouterView() },
        ), LinearLayout.LayoutParams(mp, wc))
        return box
    }

    /** Buka halaman router di dalam kolom (menggantikan daftar status sampai ditutup). */
    private fun openRouterView() {
        if (routerPane != null) return
        val holder = routerHolder ?: return
        val mp = ViewGroup.LayoutParams.MATCH_PARENT
        clearTune()
        val pane = RouterWebPane(this, pal, AiPrefs.routerHost(this), resources.displayMetrics.density) { closeRouterView() }
        routerPane = pane
        RouterNet.bindWifi(this)
        pane.open()
        holder.removeAllViews()
        holder.addView(pane.view, FrameLayout.LayoutParams(mp, mp))
        listScrollView?.visibility = View.GONE; summaryBox?.visibility = View.GONE
        settingsHolder?.visibility = View.GONE      // dibuka dari halaman pengaturan: disembunyikan, bukan ditutup
        wifiPageHolder?.visibility = View.GONE      // idem untuk halaman Pengaturan WiFi
        aiccPrevVisibility = aiccRow?.visibility ?: View.VISIBLE
        aiccRow?.visibility = View.GONE
        holder.visibility = View.VISIBLE
        setWindowFocusable(true)      // kolom login router perlu papan ketik
    }

    private fun closeRouterView() {
        val pane = routerPane ?: return
        routerPane = null
        pane.destroy()
        routerHolder?.apply { removeAllViews(); visibility = View.GONE }
        // Dibuka dari Pengaturan WiFi atau Pengaturan umum: kembali ke sana, bukan ke daftar status.
        when {
            wifiPageView != null -> wifiPageHolder?.visibility = View.VISIBLE
            settingsView != null -> settingsHolder?.visibility = View.VISIBLE
            else -> { listScrollView?.visibility = View.VISIBLE; summaryBox?.visibility = View.VISIBLE }
        }
        aiccRow?.visibility = aiccPrevVisibility
        RouterNet.release(this)
        setWindowFocusable(false)
        try {
            (getSystemService(Context.INPUT_METHOD_SERVICE) as android.view.inputmethod.InputMethodManager)
                .hideSoftInputFromWindow(root?.windowToken, 0)
        } catch (_: Exception) {
        }
    }

    /** Buka peta RF Atlas di dalam kolom (menggantikan daftar status sampai ditutup). Meniru halaman router. */
    private fun openMapView() {
        if (mapPane != null) return
        val holder = mapHolder ?: return
        val mp = ViewGroup.LayoutParams.MATCH_PARENT
        clearTune()
        val pane = NetMapPane(this, pal, resources.displayMetrics.density, onMeasuringChanged = { setLocationMode(it) }) { closeMapView() }
        mapPane = pane
        pane.open()
        holder.removeAllViews()
        holder.addView(pane.view, FrameLayout.LayoutParams(mp, mp))
        listScrollView?.visibility = View.GONE; summaryBox?.visibility = View.GONE
        aiccPrevVisibility = aiccRow?.visibility ?: View.VISIBLE
        aiccRow?.visibility = View.GONE
        holder.visibility = View.VISIBLE
        setWindowFocusable(true)      // peta perlu fokus untuk isian node dan papan klip (impor)
    }

    private fun closeMapView() {
        val pane = mapPane ?: return
        mapPane = null
        pane.destroy()
        mapHolder?.apply { removeAllViews(); visibility = View.GONE }
        listScrollView?.visibility = View.VISIBLE; summaryBox?.visibility = View.VISIBLE
        aiccRow?.visibility = aiccPrevVisibility
        setWindowFocusable(false)
        try {
            (getSystemService(Context.INPUT_METHOD_SERVICE) as android.view.inputmethod.InputMethodManager)
                .hideSoftInputFromWindow(root?.windowToken, 0)
        } catch (_: Exception) {
        }
    }

    /** Jendela kolom biasanya tidak fokus (agar aplikasi di bawahnya tak terganggu); halaman router perlu fokus untuk mengetik. */
    private fun setWindowFocusable(on: Boolean) {
        val w = wm ?: return
        val r = root ?: return
        val lp = rootLp ?: return
        lp.flags = if (on) lp.flags and WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE.inv()
        else lp.flags or WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
        lp.softInputMode = if (on) WindowManager.LayoutParams.SOFT_INPUT_ADJUST_PAN
        else WindowManager.LayoutParams.SOFT_INPUT_STATE_UNSPECIFIED
        try { w.updateViewLayout(r, lp) } catch (_: Exception) {}
    }

    private fun setSpeedNote(text: String, tone: Tone?) {
        val c = if (tone == null) cMuted else StatusTone.color(tone, pal)
        vSpeedNote?.apply { this.text = text; setTextColor(c) }
        vWifiNote?.apply { this.text = text; setTextColor(c) }
    }

    /** Jalankan [work] di thread latar (satu aksi sekaligus) lalu tampilkan hasilnya di panel. */
    private fun runSpeed(label: String, after: ((RouterResult) -> Unit)? = null, work: () -> RouterResult) {
        if (speedBusy) return
        speedBusy = true
        setSpeedNote("$label…", null)
        Thread {
            val r = try { work() } catch (e: Exception) { RouterResult(false, "Gagal: ${e.javaClass.simpleName}") }
            ui.post {
                speedBusy = false
                if (!alive) return@post
                setSpeedNote(r.text, if (r.ok) Tone.GOOD else Tone.BAD)
                if (r.needsPassword && tuneBox != null) askPassword { runSpeed(label, after, work) }
                else after?.invoke(r)
                // WiFi router restart setelah perubahan; baca ulang setelah menyala lagi.
                if (r.ok && (label.startsWith("Mempercepat") || label.startsWith("Mengembalikan") || label.startsWith("Menerapkan"))) {
                    ui.postDelayed({ if (alive && !speedBusy) runSpeed("Memeriksa router") { refreshRouterNow() } }, 20_000)
                }
            }
        }.start()
    }

    // ---- Lapis 3: sandi (sekali), atur WiFi, daftar perangkat ----

    private fun clearTune() {
        val box = tuneBox ?: return
        if (box.childCount == 0) return
        box.removeAllViews()
        if (routerPane == null && mapPane == null) setWindowFocusable(false)
        try {
            (getSystemService(Context.INPUT_METHOD_SERVICE) as android.view.inputmethod.InputMethodManager)
                .hideSoftInputFromWindow(root?.windowToken, 0)
        } catch (_: Exception) {
        }
    }

    private fun withPassword(then: () -> Unit) {
        if (speedBusy) return
        if (AiPrefs.hasRouterPassword(this)) then() else askPassword(then = then)
    }

    private fun withQosPassword(then: () -> Unit) {
        if (speedBusy) return
        if (AiPrefs.hasRouterPassword(this)) then()
        else askPassword(save = { pw -> RouterQos.savePassword(this, pw) }, then = then)
    }

    private fun askPassword(save: (String) -> RouterResult = { pw -> RouterWifi.savePassword(this, pw) }, then: () -> Unit) {
        val box = tuneBox ?: return
        clearTune()
        val input = android.widget.EditText(android.view.ContextThemeWrapper(this, android.R.style.Theme_DeviceDefault)).apply {
            hint = "Kata sandi router"
            textSize = 13f
            setTextColor(cPrimary)
            setHintTextColor(cMuted)
            inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD
        }
        box.addView(input)
        box.addView(speedPill("Simpan & lanjut", "Simpan sandi router lalu lanjutkan") {
            val pw = input.text.toString()
            if (pw.isNotEmpty()) runSpeed("Masuk ke router", { r -> if (r.ok) { clearTune(); then() } }) {
                save(pw)
            }
        })
        setWindowFocusable(true)
        input.requestFocus()
    }

    private fun showTune() {
        clearTune()
        var fields = emptyList<TuneField>()
        runSpeed("Membaca pengaturan", { r -> if (r.ok) renderTune(fields) }) {
            val (r, f) = RouterWifi.loadTune(this)
            fields = f
            r
        }
    }

    private fun renderTune(fields: List<TuneField>) {
        val box = tuneBox ?: return
        clearTune()
        val picks = HashMap<String, String>()
        fun label(t: String) = TextView(this).apply { text = t; textSize = 11f; setTextColor(cMuted); setPadding(0, dp(8), 0, 0) }
        for (f in fields) {
            val fixed = if (f.options.isEmpty()) ": ${Tune.show(f.tag, f.current)} (ubah lewat halaman router)" else ""
            box.addView(label(f.label + fixed))
            val pills = ArrayList<Pair<String, TextView>>()
            fun mark() {
                val sel = picks[f.tag] ?: f.current
                for ((v, p) in pills) p.setTextColor(if (v == sel) pal.orange else cPrimary)
                for ((v, p) in pills) p.isSelected = v == sel
            }
            for (chunk in f.options.chunked(5)) {
                val line = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
                for (v in chunk) {
                    val p = speedPill(Tune.show(f.tag, v), "${f.label} ${Tune.show(f.tag, v)}") {
                        picks[f.tag] = v
                        mark()
                        setSpeedNote("Pilihan belum diterapkan. Ketuk Terapkan.", Tone.WARN)
                    }
                    pills += v to p
                    line.addView(p, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { setMargins(dp(2), dp(4), dp(2), 0) })
                }
                box.addView(line)
            }
            mark()
        }
        box.addView(speedPill("Terapkan (WiFi restart)", "Terapkan pilihan ke router") {
            val chosen = HashMap(picks)
            runSpeed("Menerapkan pengaturan", { r -> if (r.ok) clearTune() }) { RouterWifi.applyTune(this, chosen) }
        })
    }

    private fun showDevices() {
        clearTune()
        var list = emptyList<RouterDevice>()
        runSpeed("Membaca daftar perangkat", { r ->
            if (r.ok) for (d in list) { tuneBox?.addView(TextView(this).apply {
                text = "${d.name}\n${d.ip} · ${d.mac}"
                textSize = 11.5f
                setTextColor(cPrimary)
                setPadding(0, dp(6), 0, 0)
            }) }
        }) {
            val (r, l) = RouterWifi.loadDevices(this)
            list = l
            r
        }
    }

    private fun showQos() {
        clearTune()
        runSpeed("Memeriksa QoS", { r -> if (r.ok && (r.text.startsWith("OpenWrt") || r.text.startsWith("SQM"))) renderQos() }) {
            RouterQos.check(this)
        }
    }

    private fun renderQos() {
        val box = tuneBox ?: return
        clearTune()
        fun field(hintText: String) = android.widget.EditText(android.view.ContextThemeWrapper(this, android.R.style.Theme_DeviceDefault)).apply {
            hint = hintText
            textSize = 13f
            setTextColor(cPrimary)
            setHintTextColor(cMuted)
            inputType = android.text.InputType.TYPE_CLASS_NUMBER or android.text.InputType.TYPE_NUMBER_FLAG_DECIMAL
        }
        val down = field("Kecepatan unduh nyata (Mbps)")
        val up = field("Kecepatan unggah nyata (Mbps)")
        box.addView(down)
        box.addView(up)
        box.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            fun add(v: TextView) = addView(v, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { setMargins(dp(2), dp(4), dp(2), 0) })
            add(speedPill("Terapkan SQM", "Aktifkan SQM dengan kecepatan ini (dipotong 10 persen)") {
                val d = QosPlan.parseMbps(down.text.toString())
                val u = QosPlan.parseMbps(up.text.toString())
                if (d == null || u == null) setSpeedNote("Isi kecepatan unduh dan unggah dalam Mbps (angka lebih dari 0).", Tone.WARN)
                else runSpeed("Mengatur QoS") { RouterQos.apply(this@OverlayService, d, u) }
            })
            add(speedPill("Matikan SQM", "Matikan SQM di router") { runSpeed("Mematikan QoS") { RouterQos.disable(this@OverlayService) } })
        })
        setWindowFocusable(true)
    }

    /** Baca router dan isi tiga baris status. Dipanggil dari thread latar. */
    private fun refreshRouterNow(): RouterResult {
        val (r, snap) = RouterWifi.check(this)
        ui.post {
            if (!alive) return@post
            val host = AiPrefs.routerHost(this)
            vRouter?.apply {
                text = if (r.ok) "$host · Terhubung" else host
                setTextColor(StatusTone.color(if (r.ok) Tone.GOOD else Tone.BAD, pal))
            }
            vRouterWifi?.text = snap?.wifi ?: "—"
            vRouterNet?.text = snap?.net ?: "—"
        }
        return if (r.ok) RouterResult(true, snap?.hint ?: "WiFi sudah cepat. Tidak ada yang perlu diubah.") else r
    }

    /** Profil partikel saat ini: pilihan pengguna, penghemat baterai (mati otomatis), dan "Hapus animasi". */
    private fun particleProfile(): ParticleMode.Profile = ParticleMode.profile(
        AiPrefs.particleMode(this),
        powerSave = try { power.isPowerSaveMode } catch (_: Exception) { false },
        reducedMotion = MotionPref.reduced(this),
    )

    /** Salin "label: nilai" ke papan klip (nilai dua baris digabung). */
    private fun copyRow(label: String, value: String) {
        val text = value.replace('\n', ' ').trim()
        if (text.isEmpty() || text == "—") return
        try {
            val cb = getSystemService(Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
            cb.setPrimaryClip(android.content.ClipData.newPlainText(label, text))
            android.widget.Toast.makeText(this, "$label disalin", android.widget.Toast.LENGTH_SHORT).show()
        } catch (_: Exception) {
        }
    }

    /** Simpan pilihan tema dari kolom, lalu warnai ulang kapsul dan kolom saat itu juga. */
    private fun chooseTheme(mode: String) {
        if (mode == AiPrefs.overlayTheme(this)) return
        AiPrefs.setOverlayTheme(this, mode)
        applyTheme(force = true)
    }

    private fun cardBackground() = GradientDrawable().apply {
        cornerRadius = CropFrameLayout.CARD_RADIUS_DP * resources.displayMetrics.density
        val glass = Build.VERSION.SDK_INT >= 31 &&
            (rootLp?.flags ?: 0) and WindowManager.LayoutParams.FLAG_BLUR_BEHIND != 0
        setColor(if (glass) (pal.card and 0xFFFFFF) or 0xC8000000.toInt() else pal.card)
        setStroke(dp(1), pal.cardStroke)
    }

    /**
     * Buka atau tutup kolom. Terbuka: jendela berukuran tetap (disimpan); tertutup: kapsul di tengah atas.
     * [animate] = false menutup seketika (dipakai saat AICC dibuka, supaya tidak berebut perhatian).
     */
    private fun setExpanded(v: Boolean, animate: Boolean = true) {
        val w = wm ?: return
        val col = column ?: return
        if (closing || expanded == v) return
        col.animate().cancel()
        if (v) {
            expanded = true
            peek = false
            edgeTab?.visibility = View.GONE
            badge?.visibility = View.VISIBLE
            val box = loadBox(w)
            panelBox = box
            badge?.embedded = true
            applyGlass(true)
            col.background = cardBackground()
            col.layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT
            )
            body?.alpha = 1f
            body?.visibility = View.VISIBLE
            placeBox(box)
            refreshDock()
            refreshPanel()
            if (!MotionPref.reduced(this)) {
                // Tumbuh halus dari tepi atas, seperti kapsul yang melebar.
                col.pivotX = box.width / 2f
                col.pivotY = 0f
                col.alpha = 0f
                col.scaleY = 0.94f
                col.animate().alpha(1f).scaleY(1f).setDuration(160)
                    .setInterpolator(DecelerateInterpolator()).start()
            }
        } else {
            closeSettingsView()
            closeRouterView()
            closeMapView()
            setResizing(false)
            if (animate && !MotionPref.reduced(this) && collapseAnimated()) return
            finishCollapse(landing = false)
        }
    }

    /**
     * Animasi tutup: isi kolom memudar cepat, sementara jendela menyusut dan bergeser ke bentuk dan tempat
     * kapsul (tengah atas) dengan kurva lambat di ujung. Begitu sampai, kapsul "mendarat": memantul kecil dan
     * tepinya berkilau oranye sesaat ([WEngineView.pulse]). False bila tidak bisa dianimasikan (lalu menutup biasa).
     */
    private fun collapseAnimated(): Boolean {
        val w = wm ?: return false
        val r = root ?: return false
        val lp = rootLp ?: return false
        val b = badge ?: return false
        val box = panelBox ?: return false
        val (sw, _) = ScreenMetrics.usable(this, w)
        val pillW = dp(EdgeDock.SIZE_DP)
        val pillH = pillW
        val x0 = box.left.toFloat()
        val y0 = box.top.toFloat()
        val w0 = box.width.toFloat()
        val h0 = box.height.toFloat()
        val cx0 = x0 + w0 / 2f
        val cx1 = sw - pillW / 2f
        val y1 = EdgeDock.fixedY(ScreenMetrics.usable(this, w).second, pillH).toFloat()
        closing = true
        closer = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = 300
            interpolator = PathInterpolator(0.4f, 0f, 0.2f, 1f)
            addUpdateListener { a ->
                val p = a.animatedValue as Float
                val ww = (w0 + (pillW - w0) * p).toInt()
                val hh = (h0 + (pillH - h0) * p).toInt()
                val cx = cx0 + (cx1 - cx0) * p
                lp.gravity = Gravity.TOP or Gravity.LEFT
                lp.width = ww
                lp.height = hh
                lp.x = (cx - ww / 2f).toInt()
                lp.y = (y0 + (y1 - y0) * p).toInt()
                // Isi kolom hilang di 45% awal, sebelum terpotong oleh jendela yang mengecil.
                body?.alpha = (1f - p / 0.45f).coerceIn(0f, 1f)
                try { w.updateViewLayout(r, lp) } catch (_: Exception) {}
            }
            addListener(object : AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: Animator) {
                    closer = null
                    closing = false
                    finishCollapse(landing = true)
                }
            })
            start()
        }
        return true
    }

    /** Keadaan tertutup yang sebenarnya: kapsul mandiri, jendela membungkus isi, di tengah atas. */
    private fun finishCollapse(landing: Boolean) {
        val w = wm ?: return
        val r = root ?: return
        val lp = rootLp ?: return
        val col = column ?: return
        expanded = false
        body?.visibility = View.GONE
        body?.alpha = 1f
        col.alpha = 1f
        col.scaleX = 1f
        col.scaleY = 1f
        col.background = null
        badge?.embedded = false
        peek = false
        placeClosed()
        panelBox = null
        dragStart = null
        refreshDock()
        if (landing) {
            // Mendarat: membesar sedikit lalu memantul kembali, dengan kilau oranye di tepi kapsul.
            col.post {
                val c = column ?: return@post
                c.pivotX = c.width / 2f
                c.pivotY = c.height / 2f
                c.scaleX = 1.07f
                c.scaleY = 1.07f
                c.animate().scaleX(1f).scaleY(1f).setDuration(380)
                    .setInterpolator(OvershootInterpolator(3.2f)).start()
                badge?.pulse()
            }
        }
    }

    // ---------- Ukuran kolom (ala crop) ----------

    /** Kotak kolom terbuka: yang tersimpan (dp), dipas ke layar saat ini; belum ada = ukuran awal. */
    private fun loadBox(w: WindowManager): PanelBox {
        val (sw, sh) = ScreenMetrics.usable(this, w)
        val den = resources.displayMetrics.density
        val saved = OverlayState.panelBox(this)
        return if (saved != null) {
            PanelBounds.fit(
                PanelBox((saved[0] * den).toInt(), (saved[1] * den).toInt(), (saved[2] * den).toInt(), (saved[3] * den).toInt()),
                sw, sh, (PanelBounds.MIN_W_DP * den).toInt(), (PanelBounds.MIN_H_DP * den).toInt()
            )
        } else {
            PanelBounds.defaultBox(sw, sh, den, dp(4))
        }
    }

    /** Pasang [box] ke jendela (gravity kiri-atas, posisi dan ukuran tetap) dan perbarui angka di bingkai crop. */
    private fun placeBox(box: PanelBox) {
        val w = wm ?: return
        val r = root ?: return
        val lp = rootLp ?: return
        lp.gravity = Gravity.TOP or Gravity.LEFT
        lp.x = box.left
        lp.y = box.top
        lp.width = box.width
        lp.height = box.height
        try { w.updateViewLayout(r, lp) } catch (_: Exception) {}
        val den = resources.displayMetrics.density
        crop?.setSizeDp(Math.round(box.width / den), Math.round(box.height / den))
    }

    private fun setResizing(on: Boolean) {
        if (resizing == on) return
        resizing = on
        crop?.visibility = if (on) View.VISIBLE else View.GONE
    }

    private fun onCropDrag(h: PanelHandle, dx: Int, dy: Int) {
        val w = wm ?: return
        val start = dragStart ?: return
        val (sw, sh) = ScreenMetrics.usable(this, w)
        val den = resources.displayMetrics.density
        val nb = PanelBounds.drag(
            start, h, dx, dy, sw, sh,
            (PanelBounds.MIN_W_DP * den).toInt(), (PanelBounds.MIN_H_DP * den).toInt()
        )
        if (nb != panelBox) {
            panelBox = nb
            placeBox(nb)
        }
    }

    /** Jari dilepas: simpan ukuran baru (dp) supaya kolom terbuka berikutnya memakainya. */
    private fun onCropEnd() {
        dragStart = null
        val b = panelBox ?: return
        val den = resources.displayMetrics.density
        OverlayState.setPanelBox(
            this,
            Math.round(b.left / den), Math.round(b.top / den), Math.round(b.right / den), Math.round(b.bottom / den)
        )
    }

    /** Reset: kembali ke ukuran awal (tengah atas) dan hapus ukuran tersimpan. */
    private fun resetBox() {
        val w = wm ?: return
        OverlayState.clearPanelBox(this)
        val box = loadBox(w)
        dragStart = null
        panelBox = box
        placeBox(box)
    }

    /** Setelah layar diputar: tarik kolom terbuka kembali ke dalam layar tanpa mengubah ukuran tersimpan. */
    private fun reclampPanel() {
        if (!expanded || closing || dragStart != null) return
        val w = wm ?: return
        val box = panelBox ?: return
        val (sw, sh) = ScreenMetrics.usable(this, w)
        val den = resources.displayMetrics.density
        val fitted = PanelBounds.fit(
            box, sw, sh, (PanelBounds.MIN_W_DP * den).toInt(), (PanelBounds.MIN_H_DP * den).toInt()
        )
        if (fitted != box) {
            panelBox = fitted
            placeBox(fitted)
        }
    }

    // ---------- Isi kolom ----------

    private fun refreshBadge() {
        val s = sampler ?: return
        val snap = s.sample(deviceName())
        lastSnap = snap
        downHist.add(if (snap.online) snap.downBps else 0L)
        upHist.add(if (snap.online) snap.upBps else 0L)
        neutron?.configure(particleProfile())
        badge?.update(snap)
        (edgeTab as? EdgeTabView)?.apply {
            setDot(WEngineView.toneFor(snap, pal), pal.card or 0xFF000000.toInt())
            contentDescription = "W Engine, sinyal ${WEngineView.signalWord(snap)}. Ketuk untuk menampilkan"
        }
        if (expanded) refreshPanel()
    }

    /**
     * Ikuti pilihan tema W-Enggine (pengaturan, tema WRT, atau mode sistem). Dicek tiap detik oleh [tick] dan
     * saat pengguna mengganti tema di pengaturan, jadi kapsul dan kolom rinci berganti warna tanpa menutup apa pun.
     * Isi kolom dibangun ulang (warna dibaca saat membangun); nilai barisnya diisi lagi oleh [refreshPanel].
     */
    private fun applyTheme(force: Boolean = false) {
        val col = column ?: return
        if (closing) return
        val next = OverlayTheme.engine(OverlayTheme.isDark(this), AiPrefs.accent(this))
        // force: pilihan berganti tanpa palet berganti (mis. Ikut WRT -> Gelap saat sudah gelap); isi tetap dibangun
        // ulang supaya tanda pilihan aktif di baris tema ikut pindah.
        if (next === pal && !force) return
        // Isi kolom dibangun ulang: halaman router ditutup dulu. Halaman pengaturan dibuka lagi setelahnya
        // (di posisi gulir yang sama), karena tema memang diganti dari halaman itu.
        val reopenSettings = settingsView != null
        val settingsY = settingsView?.scrollY ?: 0
        val reopenWifiPage = wifiPageView != null
        closeWifiPage()
        closeSettingsView()
        closeRouterView()
        closeMapView()
        pal = next
        badge?.palette = next
        edgeTab?.let { styleEdgeTab(it, next) }
        val old = body
        val idx = if (old != null) col.indexOfChild(old) else -1
        if (old != null && idx >= 0) {
            aiccIcon?.spinning = false
            // Daftar yang bisa digulir: pertahankan posisinya supaya tidak melompat ke atas.
            val keepY = (listScrollView as? ScrollView)?.scrollY ?: 0
            val fresh = buildBody().apply {
                visibility = old.visibility
                alpha = old.alpha
            }
            col.removeViewAt(idx)
            col.addView(fresh, idx, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
            body = fresh
            shownLines = null
            if (reopenSettings) openSettingsView(settingsY)
            if (reopenWifiPage) openWifiPage()
            if (keepY > 0) (listScrollView as? ScrollView)?.post {
                (listScrollView as? ScrollView)?.scrollTo(0, keepY)
            }
        }
        if (expanded) col.background = cardBackground()
        refreshDock()
        refreshPanel()
    }

    /** Perbarui nilai baris rincian di tempat (tanpa membangun ulang), dan baris tambahan dari WRT bila berubah. */
    private fun refreshPanel() {
        if (!expanded) return
        val s = lastSnap
        if (s != null) {
            vNetwork?.text = networkValue()
            vSignal?.apply {
                text = if (!s.online) "Offline"
                else WEngineView.signalWord(s) + (s.dbm?.let { " · $it dBm" } ?: "")
                setTextColor(WEngineView.toneFor(s, pal))
            }
            sumDown?.text = rate(if (s.online) WEngineView.fmtRate(s.downBps) else "—")
            sumUp?.text = rate(if (s.online) WEngineView.fmtRate(s.upBps) else "—")
            vDevice?.text = s.device
            vWifi?.setTextColor(StatusTone.color(StatusTone.wifi(s.online, s.link, s.level), pal))
        }
        sparkDown?.setData(downHist.normalized())
        sparkUp?.setData(upHist.normalized())
        vMock?.text = if (MockLocationState.snapshot(this)["active"] == true) "Aktif" else "Mati"
        val st = sys ?: SystemStatus(this).also { sys = it }
        vWifi?.text = st.wifiLine()
        vCpu?.text = st.cpuLine()
        vGateway?.text = st.gatewayLine()
        vDns?.text = st.dnsLine()
        vProxy?.text = st.proxyLine()
        vLinux?.text = st.linuxLine()
        vAndroid?.text = st.androidLine()
        refreshWifi()
        vCpu?.setTextColor(StatusTone.color(StatusTone.cpu(st.cpuPercent), pal))
        vProxy?.setTextColor(StatusTone.color(StatusTone.proxy(st.proxyActive), pal))
        vDns?.setTextColor(StatusTone.color(if (st.dnsViaWrt) Tone.GOOD else Tone.NORMAL, pal))
        if (shownLines != lines) {
            val box = extraBox
            if (box != null) {
                box.removeAllViews()
                for (l in lines) {
                    box.addView(TextView(this).apply {
                        text = l
                        setTextColor(cMuted)
                        textSize = 12f
                        setPadding(0, dp(4), 0, dp(4))
                    }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
                }
            }
            shownLines = lines
        }
    }

    private fun hide() {
        ui.removeCallbacks(tick)
        closeWifiPage()
        closeSettingsView()
        closeRouterView()
        closeMapView()
        aiDrawer?.hide(animated = false)
        aiDrawer = null
        aiccPanel?.hide()
        aiccPanel = null
        aiccSession = false
        openAiccRequest = null
        aiccIcon?.spinning = false
        closer?.removeAllListeners()
        closer?.cancel()
        closer = null
        closing = false
        column?.animate()?.cancel()
        try { root?.let { wm?.removeView(it) } } catch (_: Exception) {}
        root = null
        rootLp = null
        column = null
        badge = null
        edgeTab = null
        peek = false
        body = null
        crop = null
        sampler = null
        lastSnap = null
        shownLines = null
        vNetwork = null; vSignal = null; summaryBox = null; sumName = null; sumMeta = null; sumDown = null; sumUp = null; vDevice = null; vMock = null
        vWifi = null; vCpu = null; vGateway = null; vDns = null; vProxy = null; vLinux = null; vAndroid = null
        vRouter = null; vRouterWifi = null; vRouterNet = null; vSpeedNote = null
        routerHolder = null; mapHolder = null; listScrollView = null
        settingsHolder = null; settingsView = null; settingsPill = null
        wifiPageHolder = null; wifiPageView = null; vWifiNote = null
        wifiReader = null; lastWifi = null; routerLive = null
        vWName = null; vWBand = null; vWChannel = null; vWLink = null; vWSignal = null
        vWDevices = null; vWLte = null; vWData = null; vWAdvice = null
        vWIp = null; vWGateway = null; vWDns = null; vWFix = null
        liveBusy = false; liveAt = 0L; liveScanAt = 0L; liveRetryAt = 0L
        sys = null
        sparkDown = null; sparkUp = null; neutron = null
        downHist.clear(); upHist.clear()
        extraBox = null
        aiccRow = null; aiccIcon = null; aiccTitle = null; aiccSub = null
        panelBox = null
        dragStart = null
        expanded = false
        resizing = false
        alive = false
        instance = null
        OverlayState.setActive(this, false)
    }

    // ---------- Tombol AICC di dalam kolom (tanpa saklar on/off) ----------

    /** Efek tekan: mengecil sedikit lalu memantul kembali. */
    private fun pressDock(v: View, down: Boolean) {
        v.animate().cancel()
        if (down) {
            v.animate().scaleX(0.96f).scaleY(0.96f).setDuration(90).start()
        } else {
            v.animate().scaleX(1f).scaleY(1f).setDuration(220)
                .setInterpolator(android.view.animation.OvershootInterpolator(3f)).start()
        }
    }

    /**
     * Tombol AICC hanya ada selama AI dinyalakan di Pengaturan WRT dan WRT tidak di depan. Dimatikan di sana =
     * tombol (dan panel AICC yang terbuka) hilang sendiri. Teksnya mengikuti keadaan: "Buka" atau "Tutup AICC".
     */
    private fun refreshDock() {
        refreshCapsule()
        val on = AiPrefs.enabled(this)
        val show = DockRule.visible(on, NativeEvents.appInForeground)
        // Selama halaman pengaturan atau router terbuka, tombol AICC disembunyikan (jangan muncul lagi tiap detik).
        val pageOpen = settingsView != null || wifiPageView != null || routerPane != null || mapPane != null
        aiccRow?.visibility = if (show && !pageOpen) View.VISIBLE else View.GONE
        // Logo hanya berputar selama terlihat (kolom terbuka dan tombol tampil): hemat baterai.
        aiccIcon?.spinning = expanded && show
        val open = aiDrawer?.isShowing == true || aiccPanel?.isShowing == true
        aiccTitle?.text = if (open) "Tutup AICC" else "Buka asisten AI"
        aiccSub?.text = if (open) "Sesi dikunci kembali" else "Diminta PIN dulu"
        aiccRow?.contentDescription = if (open) "Tutup AICC" else "Buka AICC. Diminta PIN lebih dulu"
        if (!on && aiDrawer?.isShowing == true) aiDrawer?.hide()
        if (!on && aiccPanel?.isShowing == true) aiccPanel?.hide()
    }

    /**
     * Sembunyikan kapsul W ENGINE selama WRT di depan, tampilkan lagi begitu keluar. Service tetap hidup,
     * hanya jendelanya yang disembunyikan. Kolom yang terbuka ditutup dulu supaya muncul lagi sebagai kapsul.
     */
    private fun refreshCapsule() {
        val r = root ?: return
        val show = DockRule.capsuleVisible(NativeEvents.appInForeground)
        if (!show) {
            closer?.end()
            if (expanded) setExpanded(false, animate = false)
        }
        val want = if (show) View.VISIBLE else View.GONE
        if (r.visibility != want) r.visibility = want
    }

    /** Sesi AICC terbuka (PIN sudah benar). Berakhir saat panel/menu AICC ditutup. */
    private var aiccSession = false
    private var aiccPanel: AiPanel? = null

    /** Gerbang PIN dan pengaturan AICC. PIN benar → obrolan AICC. */
    private fun drawer(w: WindowManager): AiDrawer =
        aiDrawer ?: AiDrawer(
            this, w,
            { aiccSession = false; openCopilot() },
            { aiccSession = true; showAiccChat() },
            { refreshDock() },
        ).also { d ->
            aiDrawer = d
            d.onLock = { aiccSession = false }
            d.onThemeChanged = { applyTheme(force = true) }
        }

    /**
     * Ketuk tombol AICC (satu-satunya tombol AI di luar WRT): minta PIN dulu, lalu kolom chat AICC.
     * Bila PIN, pengaturan, atau chat AICC sedang terbuka, ketukan menutupnya: sesi AICC berakhir dan
     * ketukan berikutnya meminta PIN lagi. Kolom W Engine ditutup lebih dulu saat membuka, supaya tidak
     * menutupi PIN atau chat.
     */
    private fun onAiTap() {
        if (!AiPrefs.enabled(this) || wm == null) return
        if (nextTap() == DockRule.Tap.CLOSE) {
            aiDrawer?.takeIf { it.isShowing }?.hide()
            aiccPanel?.takeIf { it.isShowing }?.hide()
            refreshDock()
            return
        }
        setExpanded(false, animate = false)
        openAiccMenu()
    }

    /** Keadaan AICC saat ini → apa yang dilakukan ketukan berikutnya (aturannya di [DockRule.tap]). */
    private fun nextTap(): DockRule.Tap =
        DockRule.tap(aiDrawer?.isShowing == true, aiccPanel?.isShowing == true, aiccSession)

    /**
     * Kopilot ada di dalam WRT (sheet Kopilot Flutter, yang tahu halaman WebView yang terbuka). Di luar WRT
     * tidak ada panel Kopilot melayang lagi: permintaan ke Kopilot (tab Kopilot di panel AICC yang dibuka dari
     * dalam WRT lalu ditinggal) membuka WRT, sisinya dikirim lewat aksi.
     */
    private fun openCopilot() {
        openApp(if (dockOnLeft()) "copilot_left" else "copilot_right")
    }

    /**
     * Profil AICC. Sesi baru lewat PIN dulu (buat PIN bila belum ada); setelah PIN benar (atau sesi masih
     * terbuka) langsung ke obrolan AICC. Tidak berbuat apa-apa bila PIN, pengaturan, atau chat AICC sudah tampil.
     */
    private fun openAiccMenu() {
        val w = wm ?: return
        when (nextTap()) {
            DockRule.Tap.CLOSE -> Unit
            DockRule.Tap.OPEN_CHAT -> showAiccChat(animate = true)
            DockRule.Tap.ASK_PIN -> drawer(w).show(dockOnLeft(), animate = true)
        }
    }

    /** Obrolan AICC: kolom chat tempat pengguna memberi tugas dan AI mengerjakannya. */
    private fun showAiccChat(animate: Boolean = false) {
        val w = wm ?: return
        val panel = aiccPanel ?: AiPanel(this, w, aiccMode = true) { refreshDock() }.also { p ->
            aiccPanel = p
            p.onOpenCopilot = { aiccSession = false; openCopilot() }
            p.onOpenSettings = { drawer(w).show(dockOnLeft(), animate = false, settings = true) }
            p.onDismissed = { aiccSession = false }
        }
        if (!panel.isShowing) panel.show(dockOnLeft(), animate)
    }

    /**
     * Kolom di setengah kiri layar: menu AICC meluncur dari kiri. Kotak tertutup ada di tepi kanan (jadi menu
     * meluncur dari kanan); kolom terbuka mengikuti posisi tengahnya.
     */
    private fun dockOnLeft(): Boolean {
        val w = wm ?: return true
        val lp = rootLp ?: return true
        val (sw, _) = ScreenMetrics.usable(this, w)
        val cx = if (expanded) lp.x + lp.width / 2 else sw
        return cx <= sw / 2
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

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // Setelah layar diputar, beri waktu tata letak lalu tarik kolom terbuka kembali ke dalam layar.
        ui.postDelayed({ reclampPanel(); if (!expanded && !closing) placeClosed() }, 350)
        // Mode gelap/terang Android berubah: kapsul dan kolom rinci ikut bila tema mengikuti sistem/WRT.
        ui.post { applyTheme() }
    }

    override fun onDestroy() {
        tearingDown = true
        hide()
        super.onDestroy()
    }

    companion object {
        /** Keterangan awal bagian Kecepatan WiFi dan halaman pengaturan (hasil aksi router menggantinya). */
        private const val SPEED_NOTE =
            "Periksa dan percepat WiFi ada di Pengaturan WiFi. Isi kata sandi router di Pengaturan WRT › Router."

        /** Keterangan bagian WiFi di daftar (baca-saja). */
        private const val WIFI_NOTE =
            "Hanya baca, tidak meminta sandi. Nama WiFi butuh izin Lokasi dan Lokasi HP menyala. " +
                "Data router bergantung firmware; bila tidak ada, jumlah perangkat diperkirakan (±)."

        private const val WIFI_PAGE_INFO =
            "Sandi router ditanyakan sekali saat diperlukan, lalu disimpan terenkripsi (bisa diganti di " +
                "Pengaturan WRT › Router). Daftar status tidak pernah meminta sandi."

        /** Keterangan bagian Pemetaan jaringan (peta RF Atlas di dalam kolom). */
        private const val MAP_NOTE =
            "Site, sektor, dan titik ukur seluler dalam 3D. Impor: salin isi CSV atau JSON, lalu ketuk Impor data di peta."
                "dan disimpan di perangkat ini. Impor: salin isi berkas CSV/JSON dulu, lalu ketuk Impor data di peta."

        /** Lapis 2: tanya router tiap 5 detik; pindai jaringan (cadangan) dan coba ulang alamat terkunci tiap 60 detik. */
        private const val LIVE_EVERY_MS = 5_000L
        private const val SCAN_EVERY_MS = 60_000L
        private const val RETRY_LOCKED_MS = 60_000L

        const val ACTION_STOP = "com.frostbyte.wrt.STOP_OVERLAY"
        const val ACTION_STOP_AGENTS = "com.frostbyte.wrt.STOP_AGENTS"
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

        /** Dipasang service saat tombol AI tampil: membuka profil AICC dari luar (Kopilot di dalam WRT). */
        @Volatile var openAiccRequest: (() -> Unit)? = null

        /** Minta profil AICC dibuka. False bila tombol AI belum tampil (service belum hidup). */
        fun requestOpenAicc(): Boolean {
            val h = openAiccRequest ?: return false
            h()
            return true
        }

        /** True hanya selama service ini benar-benar hidup di proses ini. */
        @Volatile var alive = false

        /** Service yang sedang hidup di proses ini (untuk memberi tahu saat WRT pindah depan/belakang). */
        @Volatile private var instance: OverlayService? = null

        /** Dipanggil MainActivity saat WRT pindah ke depan atau ke belakang: tombol AI ikut muncul/hilang. */
        fun onForegroundChanged() {
            val s = instance ?: return
            s.ui.post { s.refreshDock() }
        }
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
    private const val K_DEVICE = "device_name"
    private const val K_BOX = "panel_box"

    /** Pengguna ingin panel tampil (tetap tersimpan walau proses dimatikan sistem). */
    fun setWanted(ctx: Context, v: Boolean) {
        ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE).edit().putBoolean(K_WANTED, v).apply()
    }
    fun isWanted(ctx: Context): Boolean =
        ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE).getBoolean(K_WANTED, false)

    /** Nama perangkat kustom (Setting profil) yang ditampilkan di badge W Engine. */
    fun setDeviceName(ctx: Context, name: String) {
        ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE)
            .edit().putString(K_DEVICE, name.trim().take(40)).apply()
    }
    fun deviceName(ctx: Context): String =
        ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE).getString(K_DEVICE, "")?.trim().orEmpty()

    /**
     * Kotak kolom W Engine yang terbuka (dp: kiri, atas, kanan, bawah) yang diatur pengguna lewat "Atur ukuran".
     * Null = belum pernah diatur (pakai ukuran awal).
     */
    fun setPanelBox(ctx: Context, l: Int, t: Int, r: Int, b: Int) {
        ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE)
            .edit().putString(K_BOX, PanelBounds.encode(l, t, r, b)).apply()
    }
    fun panelBox(ctx: Context): IntArray? =
        PanelBounds.decode(ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE).getString(K_BOX, null))
    fun clearPanelBox(ctx: Context) {
        ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE).edit().remove(K_BOX).apply()
    }

    // Flag tersimpan bisa basi bila proses dibunuh sistem (onDestroy tidak
    // dipanggil), jadi status "aktif" juga harus dibuktikan oleh service hidup.
    fun isActive(ctx: Context): Boolean =
        OverlayService.alive && ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE).getBoolean("active", false)
}
