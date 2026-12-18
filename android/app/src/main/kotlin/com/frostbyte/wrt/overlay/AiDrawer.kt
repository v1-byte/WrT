package com.frostbyte.wrt.overlay

import android.content.Context
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.graphics.Typeface
import com.frostbyte.wrt.NativeEvents
import com.frostbyte.wrt.access.WrtAccessibilityService

private val SAFE = AiccColors.SAFE
private val WARN = AiccColors.WARN
private val DANGER = AiccColors.DANGER
private val GOLD = AiccColors.GOLD
private val GOLD_DARK = AiccColors.GOLD_DARK

/**
 * Gerbang dan pengaturan profil AICC, meluncur dari sisi dock.
 *  - Mode biasa: layar PIN. PIN benar → [onUnlocked] membuka obrolan AICC (kolom chat tempat AI mengerjakan tugas).
 *  - Mode pengaturan ([show] dengan settings = true, dibuka dari ikon ⚙ di obrolan AICC): saklar AICC, Mode Ketat,
 *    izin, pembersihan, riwayat. Tidak minta PIN lagi karena sesi AICC sudah terbuka.
 * Profil Kopilot ada di [AiPanel]. Di dalam WRT tab Kopilot/AICC di bagian atas saling memindahkan; di luar WRT
 * tab Kopilot disembunyikan, hanya AICC.
 */
class AiDrawer(
    private val ctx: Context,
    private val wm: WindowManager,
    private val onCopilot: () -> Unit,
    /** PIN benar: buka obrolan AICC. */
    private val onUnlocked: () -> Unit,
    private val onClosed: () -> Unit,
) {
    private val density = ctx.resources.displayMetrics.density
    private fun dp(v: Int) = (v * density).toInt()
    private val ui = Handler(Looper.getMainLooper())

    /** Warna menu: dipilih tiap [show] sesuai tema W-Enggine ([OverlayTheme]). */
    private var ink = OverlayTheme.ink(true)
    private val BG: Int get() = ink.bg
    private val BTN: Int get() = ink.btn
    private val BTN_IN: Int get() = ink.btnIn
    private val STROKE: Int get() = ink.stroke
    private val TXT: Int get() = ink.txt
    private val MUTED: Int get() = ink.muted

    private var frameView: FrameLayout? = null
    private var scroll: ScrollView? = null
    private var fromLeft = true
    private var unlocked = false
    private var settingsMode = false

    /** Dipanggil saat menu ditutup (termasuk "Kunci sekarang"): sesi AICC berakhir. */
    var onLock: (() -> Unit)? = null

    /** Dipanggil setelah tema diganti di pengaturan, supaya kapsul dan kolom W-Enggine ikut berganti warna. */
    var onThemeChanged: (() -> Unit)? = null

    // PIN
    private var padlock: PadlockView? = null
    private var pinTitle: TextView? = null
    private var pinHint: TextView? = null
    private var pinDotsView: TextView? = null
    private val pinBuffer = StringBuilder()
    private var pinSetup = false
    private var pinStage = 0
    private var firstPin: String? = null

    // Panel AICC
    private var aiccIcon: AiccIconView? = null
    private var aiccStatus: TextView? = null
    private var aiccSub: TextView? = null
    private var aiccBtn: TextView? = null
    private var strictBtn: TextView? = null
    private var fullBtn: TextView? = null
    private var proBtn: TextView? = null
    private var proSub: TextView? = null
    private var proIntro: LinearLayout? = null
    private var autoFullRow: LinearLayout? = null
    private var autoFullBtn: TextView? = null
    private var autoFullArmedAt = 0L
    private var bioBtn: TextView? = null
    private var bioSub: TextView? = null
    private var volBtn: TextView? = null
    private var visionBtn: TextView? = null
    private var memoryBtn: TextView? = null
    private var pinChange = false
    private var fullArmedAt = 0L
    private var permBox: LinearLayout? = null
    private var cleanupBox: LinearLayout? = null
    private var resultView: TextView? = null

    /** Satu baris izin di panel AICC: status dan tombol yang membuka pengaturannya. */
    private class PermRow(val title: String, val granted: Boolean, val btn: String, val onOpen: () -> Unit)

    val isShowing: Boolean get() = frameView != null

    fun show(fromLeft: Boolean, animate: Boolean = true, settings: Boolean = false) {
        if (frameView != null) return
        this.fromLeft = fromLeft
        settingsMode = settings
        unlocked = settings
        ink = OverlayTheme.ink(OverlayTheme.isDark(ctx))

        val sc = ScrollView(ctx).apply { isVerticalScrollBarEnabled = false }
        scroll = sc
        // Di luar WRT hanya ada satu pintu, AICC: tab Kopilot disembunyikan (lihat DockRule.kopilotTabVisible).
        val tabs = profileTabs(ctx, active = 1, textColor = MUTED, idleBg = ink.tabIdle,
            onKopilot = { switchToCopilot() }, onAicc = {},
            showKopilot = DockRule.kopilotTabVisible(NativeEvents.appInForeground))
        val close = lbl("✕", 18f, true).apply {
            setPadding(dp(12), dp(4), dp(4), dp(4))
            contentDescription = "Tutup menu AI"
            setOnClickListener { hide() }
        }
        val header = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            if (settings) {
                // Pengaturan: panah kembali ke obrolan AICC.
                addView(lbl("←", 20f, true).apply {
                    setPadding(dp(4), dp(4), dp(12), dp(4))
                    contentDescription = "Kembali ke obrolan AICC"
                    setOnClickListener { backToChat() }
                })
            }
            addView(tabs, LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT))
            addView(View(ctx), LinearLayout.LayoutParams(0, 1, 1f)) // ruang kosong: dorong ✕ ke kanan
            addView(close)
        }
        val panel = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), dp(14), dp(14), dp(14))
            background = bg(BG, 22, STROKE)
            addView(header)
            addView(sc, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        }
        val frame = FrameLayout(ctx).apply {
            // Bottom sheet, sama dengan panel AICC: naik dari bawah, lebar layar dikurangi bingkai.
            setPadding(dp(8), 0, dp(8), dp(8))
            addView(panel, FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        }
        if (settings) showAiccPanel() else showAicc()

        val p = params(fromLeft)
        try {
            wm.addView(frame, p)
        } catch (_: Exception) {
            scroll = null
            return
        }
        frameView = frame
        if (!animate || MotionPref.reduced(ctx)) return
        // Naik dari bawah, seperti panel AICC.
        frame.translationY = p.height.toFloat()
        frame.animate().translationY(0f).setDuration(260)
            .setInterpolator(DecelerateInterpolator()).start()
    }

    /** Pengaturan → obrolan AICC, tanpa PIN lagi (sesi sudah terbuka). */
    private fun backToChat() {
        hide(animated = false)
        onUnlocked()
    }

    /** Pindah ke profil Kopilot: menu AICC ditutup tanpa animasi, lalu panel Kopilot meluncur masuk. */
    private fun switchToCopilot() {
        hide(animated = false)
        onCopilot()
    }

    fun hide(animated: Boolean = true) {
        val v = frameView ?: return
        frameView = null
        unlocked = false
        // Ditutup (bukan sekadar pindah profil): sesi AICC berakhir dan PIN diminta lagi.
        if (animated) onLock?.invoke()
        if (!animated || MotionPref.reduced(ctx)) {
            try { wm.removeView(v) } catch (_: Exception) {}
            scroll = null
            onClosed()
            return
        }
        val drop = v.height.takeIf { it > 0 }?.toFloat()
            ?: (ctx.resources.displayMetrics.heightPixels * 0.85f)
        v.animate().translationY(drop).setDuration(200)
            .withEndAction {
                try { wm.removeView(v) } catch (_: Exception) {}
                scroll = null
                onClosed()
            }.start()
    }

    /** Bottom sheet setinggi 85% area pakai, menempel di bawah. [left] tidak lagi dipakai (disimpan demi pemanggil lama). */
    @Suppress("UNUSED_PARAMETER")
    private fun params(left: Boolean) = WindowManager.LayoutParams(
        WindowManager.LayoutParams.MATCH_PARENT,
        (ScreenMetrics.usable(ctx, wm).second * 0.85f).toInt(),
        WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
        PixelFormat.TRANSLUCENT
    ).apply { gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL }

    private fun setBody(v: View) {
        scroll?.removeAllViews()
        scroll?.addView(v)
    }

    private fun showAicc() {
        if (unlocked) {
            showAiccPanel()
        } else {
            showPinScreen(setup = !AiPinLock.isSet(ctx))
        }
    }

    // ---------- Kunci PIN ----------

    private fun showPinScreen(setup: Boolean, change: Boolean = false) {
        pinBuffer.setLength(0)
        pinSetup = setup
        pinChange = change
        pinStage = if (setup) 1 else 0
        firstPin = null

        val col = column()
        col.addView(aiccLogoView(ctx, 30).apply {
            (layoutParams as LinearLayout.LayoutParams).bottomMargin = dp(2)
        })
        padlock = PadlockView(ctx).apply {
            layoutParams = LinearLayout.LayoutParams(dp(60), dp(60)).apply { topMargin = dp(2) }
            contentDescription = "Gembok AICC terkunci"
        }
        col.addView(padlock)
        pinTitle = lbl(if (change) "Masukkan PIN lama" else if (setup) "Buat PIN baru" else "Masukkan PIN", 15f, true).apply {
            gravity = Gravity.CENTER
            setPadding(0, dp(8), 0, 0)
        }
        col.addView(pinTitle)
        pinDotsView = lbl("", 18f).apply {
            gravity = Gravity.CENTER
            setPadding(0, dp(4), 0, dp(2))
        }
        col.addView(pinDotsView)
        pinHint = lbl(
            if (change) "Untuk mengganti PIN, buktikan dulu PIN lama." else if (setup) "PIN 4–8 digit. Jangan bagikan ke siapa pun." else "Dikunci PIN.",
            12f, false, MUTED
        ).apply { gravity = Gravity.CENTER }
        col.addView(pinHint)
        col.addView(keypad())
        if (change) {
            col.addView(button("Batal") {
                pinChange = false
                showAiccPanel()
            }.also { (it.layoutParams as LinearLayout.LayoutParams).topMargin = dp(10) })
        }
        setBody(col)
        refreshDots()
    }

    private fun keypad(): LinearLayout {
        val grid = column()
        val rows = listOf(
            listOf("1", "2", "3"), listOf("4", "5", "6"), listOf("7", "8", "9"), listOf("⌫", "0", "OK")
        )
        for (r in rows) {
            val row = LinearLayout(ctx).apply { orientation = LinearLayout.HORIZONTAL }
            for (k in r) {
                row.addView(key(k).apply {
                    layoutParams = LinearLayout.LayoutParams(0, dp(48), 1f).apply {
                        setMargins(dp(3), dp(3), dp(3), dp(3))
                    }
                })
            }
            grid.addView(row, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        }
        return grid
    }

    private fun key(k: String): TextView = TextView(ctx).apply {
        text = k
        contentDescription = when (k) {
            "⌫" -> "Hapus digit"
            "OK" -> "Kirim PIN"
            else -> "Angka $k"
        }
        textSize = 18f
        setTextColor(TXT)
        typeface = Typeface.DEFAULT_BOLD
        gravity = Gravity.CENTER
        background = bg(BTN, 14, STROKE)
        setOnClickListener {
            when (k) {
                "⌫" -> if (pinBuffer.isNotEmpty()) pinBuffer.setLength(pinBuffer.length - 1)
                "OK" -> onSubmit()
                else -> if (pinBuffer.length < 8) pinBuffer.append(k)
            }
            refreshDots()
        }
    }

    private fun refreshDots() {
        val n = pinBuffer.length
        pinDotsView?.text = "●".repeat(n) + "○".repeat((4 - n).coerceAtLeast(0))
        pinDotsView?.contentDescription = "PIN: $n digit dimasukkan"
    }

    private fun onSubmit() {
        val pin = pinBuffer.toString()
        if (pin.length < 4) {
            pinHint?.text = "PIN minimal 4 digit."
            return
        }
        if (pinChange) {
            handlePinChange(pin)
            return
        }
        if (pinSetup) {
            if (pinStage == 1) {
                firstPin = pin
                pinStage = 2
                pinBuffer.setLength(0)
                pinTitle?.text = "Ulangi PIN"
                pinHint?.text = "Masukkan PIN yang sama sekali lagi."
                refreshDots()
                return
            }
            if (pin != firstPin) {
                pinStage = 1
                firstPin = null
                pinBuffer.setLength(0)
                pinTitle?.text = "Buat PIN baru"
                pinHint?.text = "PIN tidak sama. Ulangi dari awal."
                padlock?.shake()
                refreshDots()
                return
            }
            AiPinLock.setPin(ctx, pin)
            pinSetup = false
            unlockedSuccess()
            return
        }
        when (AiPinLock.verify(ctx, pin)) {
            AiPinLock.Result.OK -> unlockedSuccess()
            AiPinLock.Result.WRONG -> {
                pinBuffer.setLength(0)
                refreshDots()
                padlock?.shake()
                pinHint?.text = if (AiPinLock.lockSecondsLeft(ctx) > 0) {
                    "Terlalu banyak percobaan. Coba lagi dalam ${AiPinLock.lockSecondsLeft(ctx)} detik."
                } else {
                    "PIN salah. Sisa ${AiPinLock.attemptsLeft(ctx)} percobaan."
                }
            }
            AiPinLock.Result.LOCKED -> {
                pinBuffer.setLength(0)
                refreshDots()
                pinHint?.text = "Terlalu banyak percobaan. Coba lagi dalam ${AiPinLock.lockSecondsLeft(ctx)} detik."
            }
        }
    }

    /** Alur ganti PIN: 0 = PIN lama, 1 = PIN baru, 2 = ulangi PIN baru. */
    private fun handlePinChange(pin: String) {
        fun reset() { pinBuffer.setLength(0); refreshDots() }
        when (pinStage) {
            0 -> when (AiPinLock.verify(ctx, pin)) {
                AiPinLock.Result.OK -> {
                    pinStage = 1
                    reset()
                    pinTitle?.text = "PIN baru"
                    pinHint?.text = "PIN 4–8 digit. Jangan bagikan ke siapa pun."
                }
                AiPinLock.Result.WRONG -> {
                    reset()
                    padlock?.shake()
                    pinHint?.text = if (AiPinLock.lockSecondsLeft(ctx) > 0) {
                        "Terlalu banyak percobaan. Coba lagi dalam ${AiPinLock.lockSecondsLeft(ctx)} detik."
                    } else {
                        "PIN lama salah. Sisa ${AiPinLock.attemptsLeft(ctx)} percobaan."
                    }
                }
                AiPinLock.Result.LOCKED -> {
                    reset()
                    pinHint?.text = "Terlalu banyak percobaan. Coba lagi dalam ${AiPinLock.lockSecondsLeft(ctx)} detik."
                }
            }
            1 -> {
                firstPin = pin
                pinStage = 2
                reset()
                pinTitle?.text = "Ulangi PIN baru"
                pinHint?.text = "Masukkan PIN baru yang sama sekali lagi."
            }
            else -> {
                if (pin != firstPin) {
                    pinStage = 1
                    firstPin = null
                    reset()
                    pinTitle?.text = "PIN baru"
                    pinHint?.text = "PIN tidak sama. Ulangi dari awal."
                    padlock?.shake()
                    return
                }
                AiPinLock.setPin(ctx, pin)
                pinChange = false
                firstPin = null
                showAiccPanel()
                showResult("PIN berhasil diganti.")
            }
        }
    }

    private fun unlockedSuccess() {
        unlocked = true
        padlock?.setOpen(true)
        padlock?.contentDescription = "Gembok AICC terbuka"
        pinHint?.text = "Terbuka."
        ui.postDelayed({
            if (frameView != null) {
                hide(animated = false)
                onUnlocked()
            }
        }, 520)
    }

    // ---------- Panel AICC ----------

    private fun showAiccPanel() {
        val col = column()
        col.addView(aiccLogoView(ctx, 40).apply {
            (layoutParams as LinearLayout.LayoutParams).bottomMargin = dp(4)
        })
        val mp = ViewGroup.LayoutParams.MATCH_PARENT
        val wc = ViewGroup.LayoutParams.WRAP_CONTENT

        // ---- Status dan saklar AICC ----
        val statusCard = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(10), dp(12), dp(10))
            background = bg(BTN, 18, STROKE)
            layoutParams = LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(10) }
        }
        val icon = AiccIconView(ctx).apply {
            layoutParams = LinearLayout.LayoutParams(dp(176), dp(58)).apply { gravity = Gravity.CENTER_HORIZONTAL }
            // Ikon hiasan: statusnya sudah dibacakan dari teks di sebelahnya.
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            pro = AiPrefs.pro(ctx)
        }
        aiccIcon = icon
        val texts = column().apply {
            setPadding(0, 0, dp(8), 0)
            layoutParams = LinearLayout.LayoutParams(0, wc, 1f)
        }
        val status = lbl("", 15f, true)
        val sub = lbl("", 12f, false, MUTED)
        aiccStatus = status
        aiccSub = sub
        texts.addView(status)
        texts.addView(sub)
        val toggle = pill("") { toggleAicc() }
        aiccBtn = toggle
        // Logo AiC-C jadi spanduk di atas kartu; kartu hanya berisi status dan saklar.
        col.addView(icon)
        statusCard.addView(texts)
        statusCard.addView(toggle)
        col.addView(statusCard)

        // ---- AiCC Pro ----
        col.addView(LinearLayout(ctx).apply {
            setPadding(dp(4), dp(14), dp(4), dp(2))
            addView(proTitleView(16))
        })
        val proToggle = pill("") { togglePro() }
        proBtn = proToggle
        col.addView(settingRow("AiCC Pro", "", GOLD, proToggle, titleView = proTitleView(20)) { proSub = it })

        // Penjelasan singkat, tampil sekali sebelum Pro pertama kali dinyalakan.
        val intro = column().apply {
            setPadding(dp(14), dp(12), dp(14), dp(12))
            background = bg(BTN_IN, 16, GOLD)
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(6) }
        }
        intro.addView(LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(lbl("Selamat datang di", 14f, true, ink.accentText(GOLD)).apply { setPadding(0, 0, dp(8), 0) })
            addView(proTitleView(22))
        })
        intro.addView(lbl("• Agen sampai ${AiAgent.PRO_MAX_STEPS} langkah per tugas (gratis: ${AiAgent.MAX_STEPS})", 12f, false, TXT))
        intro.addView(lbl("• Model premium: Claude Sonnet 4.5, GPT-5, Gemini 2.5 Pro, Grok 4", 12f, false, TXT))
        intro.addView(lbl("• Otomatis Penuh: langkah aman jalan sendiri tanpa tanya", 12f, false, TXT))
        intro.addView(lbl(
            "Tetap selalu minta izin: langkah berisiko, layar WRT, dan Pengaturan Android. Tombol selalu tersedia. Penggunaan model mengikuti kuota dan billing provider yang kamu pilih.",
            12f, false, MUTED
        ).apply { setPadding(0, dp(6), 0, dp(8)) })
        val introBtns = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(mp, wc)
        }
        introBtns.addView(miniButton("Nanti") { proIntro?.visibility = View.GONE })
        introBtns.addView(miniButton("Aktifkan Pro") {
            AiPrefs.setProIntroSeen(ctx)
            proIntro?.visibility = View.GONE
            togglePro()
        })
        intro.addView(introBtns)
        proIntro = intro
        col.addView(intro)
        val afToggle = pill("") { toggleAutoFull() }
        autoFullBtn = afToggle
        val afRow = settingRow(
            "Otomatis Penuh",
            "Langkah aman jalan tanpa tanya. Langkah berisiko, layar WRT, dan Pengaturan tetap minta izin.",
            WARN, afToggle
        )
        autoFullRow = afRow
        col.addView(afRow)

        // ---- Keamanan ----
        col.addView(section("Keamanan", SAFE))
        val strict = pill("") { toggleStrict() }
        strictBtn = strict
        col.addView(settingRow("Mode Ketat", "Setiap aksi AI minta izin", SAFE, strict))
        val bio = pill("") { toggleBio() }
        bioBtn = bio
        col.addView(settingRow("Sidik jari untuk langkah berisiko", "", SAFE, bio) { bioSub = it })
        val vol = pill("") { toggleVol() }
        volBtn = vol
        col.addView(settingRow(
            "Stop dengan Volume Bawah 2×",
            "Saat agen bekerja. Nyalakan ulang layanan Aksesibilitas WRT sekali setelah pembaruan.",
            SAFE, vol
        ))

        val vis = pill("") { toggleVision() }
        visionBtn = vis
        col.addView(settingRow(
            "Mode Visual",
            "Untuk game, canvas, dan tombol tanpa label: tangkapan layar dikirim ke penyedia AI dan AI boleh mengetuk titik (selalu minta izin). Tidak dikirim bila ada kolom kata sandi. Butuh Android 11+ dan model yang menerima gambar; nyalakan ulang layanan Aksesibilitas WRT sekali setelah pembaruan.",
            WARN, vis
        ))

        val mem = pill("") { toggleMemory() }
        memoryBtn = mem
        col.addView(settingRow(
            "Ingatan",
            "Simpan obrolan dan ringkasan tugas di perangkat (terenkripsi, 14 hari) supaya tidak mulai dari nol, dan tugas yang terhenti bisa dilanjutkan. Isi layar tidak pernah disimpan; kata sandi, kartu, OTP, dan kunci disamarkan. Mematikan ini juga menghapus semuanya.",
            SAFE, mem
        ))

        // ---- Tampilan ----
        col.addView(section("Tampilan", SAFE))
        col.addView(themeRow())

        // ---- Akses lanjutan ----
        col.addView(section("Akses lanjutan", DANGER))
        val full = pill("") { toggleFull() }
        fullBtn = full
        col.addView(settingRow(
            "Kendali Penuh",
            "AI boleh mengoperasikan Pengaturan, Wi-Fi, dan izin. Setiap langkah tetap minta persetujuan.",
            DANGER, full
        ))

        // ---- Aksi cepat ----
        val actions = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(8) }
        }
        actions.addView(miniButton("Hentikan") {
            showResult("${AgentControl.stopAll()} agen dihentikan.")
        })
        actions.addView(miniButton("Riwayat") { showResult(historyText()) })
        actions.addView(miniButton("Log") { showResult(lastLogText()) })
        actions.addView(miniButton("Lupakan") {
            MemoryStore.wipe(ctx)
            showResult("Ingatan dihapus: obrolan, catatan tugas, dan tugas yang terhenti.")
        })
        col.addView(actions)

        // Hasil aksi tampil tepat di bawah tombolnya, bukan di dasar panel yang panjang.
        val result = lbl("", 12f, false, MUTED).apply {
            setPadding(dp(12), dp(8), dp(12), dp(8))
            background = bg(BTN_IN, 14, STROKE)
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(8) }
        }
        resultView = result
        col.addView(result)

        // ---- Izin: satu kartu, setiap baris punya tombol buka pengaturannya ----
        col.addView(sectionTitle("Izin"))
        permBox = column().also { col.addView(it) }

        // ---- Pembersihan: pindai dulu, lalu setujui per kelompok atau pulihkan dari tong ----
        col.addView(sectionTitle("Pembersihan"))
        col.addView(button("Pindai Unduhan (hanya membaca)") {
            runBg(onDone = { showGroups() }) {
                Cleanup.scanAndRemember(ctx).substringBefore("\nPindahkan ke tong dengan trash_group")
            }
        })
        col.addView(button("Pindai galeri (hanya membaca)") {
            runBg { Cleanup.scanPhotosAndRemember(ctx) }
        })
        col.addView(button("Isi tong WRT") { showTrash() })
        cleanupBox = column().also { col.addView(it) }

        col.addView(button("Ganti PIN") {
            showPinScreen(setup = false, change = true)
        }.also { (it.layoutParams as LinearLayout.LayoutParams).topMargin = dp(20) })

        col.addView(button("Kunci sekarang") {
            hide()
        }.also { (it.layoutParams as LinearLayout.LayoutParams).topMargin = dp(8) })

        setBody(col)
        refreshAiccPanel()
    }

    /** Kartu tema: empat pilihan sebaris. Pilihan aktif berwarna oranye; mengetuk langsung menerapkannya. */
    private fun themeRow(): LinearLayout {
        val current = OverlayTheme.normalize(AiPrefs.overlayTheme(ctx))
        val mp = ViewGroup.LayoutParams.MATCH_PARENT
        val wc = ViewGroup.LayoutParams.WRAP_CONTENT
        val card = column().apply {
            setPadding(dp(12), dp(10), dp(12), dp(10))
            background = bg(BTN, 16, STROKE)
            layoutParams = LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(6) }
        }
        card.addView(lbl("Tema", 13f, true))
        card.addView(lbl(OverlayTheme.describe(current), 12f, false, MUTED))
        val seg = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(8) }
        }
        for (m in OverlayTheme.MODES) {
            val on = m == current
            val name = OverlayTheme.label(m)
            seg.addView(TextView(ctx).apply {
                text = name
                contentDescription = "Tema $name" + if (on) ", dipilih" else ""
                textSize = 12f
                typeface = Typeface.DEFAULT_BOLD
                gravity = Gravity.CENTER
                minHeight = dp(48)
                setTextColor(if (on) ink.onFill else TXT)
                setPadding(dp(4), dp(11), dp(4), dp(11))
                background = bg(if (on) PROFILE_AICC else BTN_IN, 14, STROKE)
                layoutParams = LinearLayout.LayoutParams(0, wc, 1f).apply { setMargins(dp(2), 0, dp(2), 0) }
                setOnClickListener { applyTheme(m) }
            })
        }
        card.addView(seg)
        return card
    }

    /** Simpan tema lalu bangun ulang menu pengaturan supaya warnanya langsung berganti; posisi gulir dipertahankan. */
    private fun applyTheme(mode: String) {
        if (OverlayTheme.normalize(mode) == AiPrefs.overlayTheme(ctx)) return
        AiPrefs.setOverlayTheme(ctx, mode)
        onThemeChanged?.invoke()
        val y = scroll?.scrollY ?: 0
        val left = fromLeft
        hide(animated = false)
        show(left, animate = false, settings = true)
        scroll?.post { scroll?.scrollTo(0, y) }
        showResult("Tema: ${OverlayTheme.label(mode)}. Kapsul, kolom rinci, dan menu ini langsung berganti; panel obrolan memakai tema ini saat dibuka lagi.")
    }

    private fun toggleAicc() {
        val on = !AiPrefs.aicc(ctx)
        AiPrefs.setAicc(ctx, on)
        if (!on) AgentControl.stopAll()
        refreshAiccPanel()
        showResult(if (on) "AICC aktif." else "AICC nonaktif. Semua agen dihentikan.")
    }

    private fun toggleFull() {
        if (AiPrefs.agentSettings(ctx)) {
            AiPrefs.setAgent(ctx, AiPrefs.agent(ctx), false, false)
            fullArmedAt = 0L
            refreshAiccPanel()
            showResult("Kendali Penuh dimatikan. AI kembali dibatasi dan tidak bisa menyentuh Pengaturan.")
            return
        }
        val now = System.currentTimeMillis()
        if (now - fullArmedAt > 6000L) {
            fullArmedAt = now
            showResult("Ketuk sekali lagi (dalam 6 detik) untuk menyalakan Kendali Penuh. " +
                "AI akan bisa membuka dan mengubah Pengaturan, tetapi SETIAP langkah menunggu persetujuanmu, " +
                "dan penunjuk akan menunjukkan apa yang akan disentuh sebelum kamu menyetujui.")
            return
        }
        fullArmedAt = 0L
        AiPrefs.setAgent(ctx, true, false, true)
        refreshAiccPanel()
        showResult("Kendali Penuh aktif. Setiap langkah akan meminta persetujuanmu. Tombol Hentikan selalu tersedia.")
    }

    private fun togglePro() {
        val on = !AiPrefs.pro(ctx)
        // Pertama kali menyalakan: tampilkan penjelasan dulu, aktif setelah "Aktifkan Pro".
        if (on && !AiPrefs.proIntroSeen(ctx)) {
            proIntro?.visibility = View.VISIBLE
            return
        }
        AiPrefs.setPro(ctx, on)
        refreshAiccPanel()
        showResult(
            if (on) "AiCC Pro aktif: agen sampai ${AiAgent.PRO_MAX_STEPS} langkah, model premium terbuka, dan Otomatis Penuh tersedia."
            else "AiCC Pro nonaktif. Batas kembali ${AiAgent.MAX_STEPS} langkah dan Otomatis Penuh dimatikan."
        )
    }

    private fun toggleAutoFull() {
        if (!AiPrefs.pro(ctx)) { showResult("Otomatis Penuh khusus AiCC Pro."); return }
        if (AiPrefs.autoFull(ctx)) {
            AiPrefs.setAutoFull(ctx, false)
            autoFullArmedAt = 0L
            refreshAiccPanel()
            showResult("Otomatis Penuh dimatikan.")
            return
        }
        val now = System.currentTimeMillis()
        if (now - autoFullArmedAt > 6000L) {
            autoFullArmedAt = now
            showResult("Ketuk sekali lagi (dalam 6 detik) untuk menyalakan Otomatis Penuh. " +
                "Langkah aman akan jalan sendiri tanpa tanya. Langkah berisiko, layar WRT, dan Pengaturan tetap menunggu persetujuanmu. Tombol selalu tersedia.")
            return
        }
        autoFullArmedAt = 0L
        AiPrefs.setAutoFull(ctx, true)
        refreshAiccPanel()
        showResult("Otomatis Penuh aktif.")
    }

    private fun toggleBio() {
        val on = !AiPrefs.bioRisky(ctx)
        AiPrefs.setBioRisky(ctx, on)
        refreshAiccPanel()
        showResult(
            if (!on) "Verifikasi sidik jari untuk langkah berisiko dimatikan."
            else if (AiBiometric.available(ctx)) "Langkah berisiko kini butuh sidik jari atau kunci layar."
            else "Dinyalakan, tetapi perangkat ini belum mendukung (butuh Android 11+ dan sidik jari/kunci layar terdaftar). Sementara itu persetujuan biasa yang berlaku."
        )
    }

    private fun toggleVol() {
        val on = !AiPrefs.volStop(ctx)
        AiPrefs.setVolStop(ctx, on)
        refreshAiccPanel()
        showResult(if (on) "Tekan Volume Bawah dua kali cepat untuk menghentikan agen." else "Stop dengan tombol volume dimatikan.")
    }

    private fun toggleVision() {
        val on = !AiPrefs.vision(ctx)
        AiPrefs.setVision(ctx, on)
        refreshAiccPanel()
        showResult(
            if (on) "Mode Visual aktif: pada layar yang tidak terbaca sebagai teks, tangkapan layar dikirim ke ${AiEndpoint.label(ctx)}. Ketukan berdasarkan gambar selalu minta izin."
            else "Mode Visual nonaktif: tidak ada tangkapan layar yang dikirim."
        )
    }

    private fun toggleMemory() {
        val on = !AiPrefs.memory(ctx)
        AiPrefs.setMemory(ctx, on)
        refreshAiccPanel()
        showResult(
            if (on) "Ingatan aktif: obrolan dan ringkasan tugas disimpan terenkripsi di perangkat selama 14 hari."
            else "Ingatan nonaktif dan semua yang tersimpan dihapus."
        )
    }

    private fun toggleStrict() {
        val on = !AiPrefs.strict(ctx)
        AiPrefs.setStrict(ctx, on)
        refreshAiccPanel()
        showResult(if (on) "Mode Ketat aktif: setiap aksi AI minta izin." else "Mode Ketat nonaktif.")
    }

    private fun refreshAiccPanel() {
        val on = AiPrefs.aicc(ctx)
        aiccIcon?.spinning = on
        aiccStatus?.text = if (on) "Aktif" else "Nonaktif"
        aiccSub?.text = if (on) "Agen AI boleh bekerja" else "Agen AI tidak bisa dijalankan"
        setPill(aiccBtn, on, if (on) "Matikan" else "Nyalakan",
            if (on) "AICC aktif, ketuk untuk mematikan" else "AICC nonaktif, ketuk untuk menyalakan")
        val strict = AiPrefs.strict(ctx)
        setPill(strictBtn, strict, if (strict) "Aktif" else "Mati",
            if (strict) "Mode Ketat aktif, ketuk untuk mematikan" else "Mode Ketat nonaktif, ketuk untuk menyalakan")
        val bio = AiPrefs.bioRisky(ctx)
        setPill(bioBtn, bio, if (bio) "Aktif" else "Mati",
            if (bio) "Sidik jari untuk langkah berisiko aktif, ketuk untuk mematikan" else "Sidik jari untuk langkah berisiko nonaktif, ketuk untuk menyalakan")
        bioSub?.text = if (AiBiometric.available(ctx)) "Izinkan langkah sensitif harus lolos verifikasi" else "Belum tersedia di perangkat ini"
        val vi = AiPrefs.vision(ctx)
        setPill(visionBtn, vi, if (vi) "Aktif" else "Mati",
            if (vi) "Mode Visual aktif, ketuk untuk mematikan" else "Mode Visual nonaktif, ketuk untuk menyalakan")
        val me = AiPrefs.memory(ctx)
        setPill(memoryBtn, me, if (me) "Aktif" else "Mati",
            if (me) "Ingatan aktif, ketuk untuk mematikan dan menghapus" else "Ingatan nonaktif, ketuk untuk menyalakan")
        val vs = AiPrefs.volStop(ctx)
        setPill(volBtn, vs, if (vs) "Aktif" else "Mati",
            if (vs) "Stop volume aktif, ketuk untuk mematikan" else "Stop volume nonaktif, ketuk untuk menyalakan")
        val pro = AiPrefs.pro(ctx)
        aiccIcon?.pro = pro
        proSub?.text = if (pro) "Sampai ${AiAgent.PRO_MAX_STEPS} langkah · model premium · Otomatis Penuh"
            else "Buka ${AiAgent.PRO_MAX_STEPS} langkah, model premium, Otomatis Penuh"
        setPill(proBtn, pro, if (pro) "Aktif" else "Mati",
            if (pro) "AiCC Pro aktif, ketuk untuk mematikan" else "AiCC Pro nonaktif, ketuk untuk menyalakan")
        // Tetap terlihat tapi redup dan bergembok saat bukan Pro, supaya pengguna tahu fitur ini ada.
        autoFullRow?.alpha = if (pro) 1f else 0.5f
        val af = AiPrefs.autoFull(ctx)
        setPill(autoFullBtn, af, if (af) "Aktif" else if (pro) "Mati" else "Pro",
            if (af) "Otomatis Penuh aktif, ketuk untuk mematikan"
            else if (pro) "Otomatis Penuh nonaktif, ketuk dua kali untuk menyalakan"
            else "Otomatis Penuh terkunci, butuh AiCC Pro")
        val full = AiPrefs.agentSettings(ctx)
        setPill(fullBtn, full, if (full) "Aktif" else "Mati",
            if (full) "Kendali Penuh aktif, ketuk untuk mematikan" else "Kendali Penuh nonaktif, ketuk dua kali untuk menyalakan")
        refreshPermissions()
    }

    /** Status izin dalam satu kartu. Setiap baris punya tombol "Buka" ke pengaturannya. Dibangun ulang tiap panel diperbarui. */
    private fun refreshPermissions() {
        val box = permBox ?: return
        box.removeAllViews()
        val rows = listOf(
            PermRow("Kopilot AI dinyalakan", AiPrefs.enabled(ctx), "Buka") {
                openFromMenu { openWrtApp(ctx) }
            },
            PermRow("Mode Kerjakan diizinkan", AiPrefs.agent(ctx), "Buka") {
                openFromMenu { openWrtApp(ctx) }
            },
            PermRow("Layanan aksesibilitas WRT AI", WrtAccessibilityService.isEnabled(ctx), "Buka") {
                openFromMenu { WrtAccessibilityService.openSettings(ctx) }
            },
            PermRow("Tanpa pembatasan baterai (agar layanan tidak dimatikan)", isBatteryExempt(ctx), "Buka") {
                openFromMenu { openBatterySettings(ctx) }
            },
            PermRow("Tampil di atas aplikasi lain", Settings.canDrawOverlays(ctx), "Buka") {
                openFromMenu { openOverlaySettings(ctx) }
            },
            PermRow("Akses semua file (Unduhan, galeri)", Cleanup.hasAllFilesAccess(), "Buka") {
                openFromMenu { openAllFilesSettings(ctx) }
            },
        )
        val card = column().apply {
            setPadding(dp(12), dp(4), dp(8), dp(4))
            background = bg(BTN, 16, STROKE)
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = dp(8) }
        }
        for (r in rows) {
            val row = LinearLayout(ctx).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(0, dp(6), 0, dp(6))
            }
            val label = lbl((if (r.granted) "Aktif · " else "Belum · ") + r.title, 13f).apply {
                contentDescription = spokenLabel(r.title) + if (r.granted) ", sudah diizinkan" else ", belum diizinkan"
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            }
            row.addView(label)
            row.addView(pill(r.btn, filled = !r.granted) { r.onOpen() }.apply {
                contentDescription = "Buka pengaturan: ${spokenLabel(r.title)}"
            })
            card.addView(row)
        }
        box.addView(card)
    }

    /** Menu ditutup dulu supaya halaman yang dibuka tidak tertutup panel ini. Menu akan terkunci lagi saat dibuka. */
    private fun openFromMenu(action: () -> Unit) {
        hide()
        action()
    }

    /** Pemindaian dan pemindahan membaca atau menulis banyak berkas, jadi dijalankan di luar thread utama. */
    private fun runBg(onDone: () -> Unit = {}, work: () -> String) {
        showResult("Memproses…")
        Thread {
            val msg = try {
                work()
            } catch (e: Exception) {
                "Gagal: ${e.message ?: e.javaClass.simpleName}"
            }
            ui.post {
                showResult(msg)
                onDone()
            }
        }.start()
    }

    private fun showResult(msg: String) {
        resultView?.let {
            it.text = msg
            it.visibility = if (msg.isBlank()) View.GONE else View.VISIBLE
        }
    }

    /** Kelompok dari pindai Unduhan, masing-masing dengan persetujuannya sendiri. */
    private fun showGroups() {
        val box = cleanupBox ?: return
        box.removeAllViews()
        val groups = Cleanup.currentGroups()
        if (groups.isEmpty()) {
            box.addView(hintText("Tidak ada kelompok. Ketuk “Pindai Unduhan” untuk mencari ulang."))
            return
        }
        for (g in groups) box.addView(groupCard(g))
    }

    /** Satu kelompok dengan persetujuannya. Tombol kedua memastikan, jadi tidak ada file yang pindah tanpa konfirmasi. */
    private fun groupCard(g: CleanupGroup): LinearLayout {
        val card = infoCard("[${g.id}] ${g.title}", "${g.files.size} file · ${Cleanup.fmt(g.bytes)}")
        val act = column()
        card.addView(act)
        fun initial() {
            act.removeAllViews()
            act.addView(button("Pindahkan ke tong", fill = BTN_IN) {
                act.removeAllViews()
                act.addView(hintText(
                    "Pindahkan ${g.files.size} file ke tong WRT? File bisa dipulihkan lagi dari menu ini."
                ))
                act.addView(button("Ya, pindahkan kelompok ini", fill = BTN_IN) {
                    runBg(onDone = { showGroups() }) { Cleanup.trashGroupNow(ctx, g.id) }
                })
                act.addView(button("Batal", fill = BTN_IN) { initial() })
            })
        }
        initial()
        return card
    }

    /** Isi tong WRT, dengan tombol pulihkan untuk setiap berkas. */
    private fun showTrash() {
        val box = cleanupBox ?: return
        box.removeAllViews()
        val items = CleanupTrash.list(ctx)
        if (items.isEmpty()) {
            box.addView(hintText("Tong WRT kosong."))
            return
        }
        box.addView(hintText("${items.size} berkas di tong WRT. “Pulihkan” mengembalikannya ke lokasi asal."))
        for (o in items.take(20)) {
            val name = o.optString("name")
            val card = infoCard(o.optString("orig").substringAfterLast('/'), Cleanup.fmt(o.optLong("size")))
            card.addView(button("Pulihkan", fill = BTN_IN) {
                runBg(onDone = { showTrash() }) { CleanupTrash.restore(ctx, name) }
            })
            box.addView(card)
        }
        if (items.size > 20) box.addView(hintText("… +${items.size - 20} berkas lainnya tidak ditampilkan."))
    }

    private fun historyText(): String {
        val items = AgentHistory.list(ctx).take(10)
        if (items.isEmpty()) return "Belum ada riwayat tugas."
        return items.mapIndexed { i, o ->
            "${i + 1}. ${o.optString("status")} · ${o.optString("task")} · ${o.optInt("steps")} langkah"
        }.joinToString("\n")
    }

    private fun lastLogText(): String =
        AgentHistory.list(ctx).firstOrNull()?.optString("log")?.takeIf { it.isNotBlank() }?.takeLast(2500)
            ?: "Belum ada log."

    // ---------- Pembantu tampilan ----------

    private fun column(): LinearLayout = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
    }

    private fun bg(color: Int, radius: Int, strokeColor: Int): GradientDrawable = GradientDrawable().apply {
        setColor(color)
        cornerRadius = dp(radius).toFloat()
        setStroke(dp(1), strokeColor)
    }

    private fun lbl(s: String, size: Float, bold: Boolean = false, color: Int = TXT): TextView =
        TextView(ctx).apply {
            text = s
            textSize = size
            setTextColor(color)
            if (bold) typeface = Typeface.DEFAULT_BOLD
        }

    private fun sectionTitle(s: String): TextView = lbl(s, 12f, true, MUTED).apply {
        setPadding(dp(4), dp(16), dp(4), 0)
    }

    private fun hintText(s: String): TextView = lbl(s, 12f, false, MUTED).apply {
        setPadding(dp(4), dp(8), dp(4), 0)
    }

    private fun button(label: String, fill: Int = BTN, onTap: () -> Unit): TextView = TextView(ctx).apply {
        text = stripPictographs(label)
        contentDescription = spokenLabel(label).ifEmpty { null }
        textSize = 13f
        setTextColor(TXT)
        gravity = Gravity.CENTER_VERTICAL or Gravity.START
        minHeight = dp(48)
        setPadding(dp(14), dp(11), dp(14), dp(11))
        background = bg(fill, 14, STROKE)
        layoutParams = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT
        ).apply { topMargin = dp(8) }
        setOnClickListener { onTap() }
    }

    /** Tombol kecil di sisi kanan baris. [filled] = ditonjolkan (oranye). */
    private fun pill(label: String, filled: Boolean = false, onTap: () -> Unit): TextView = TextView(ctx).apply {
        text = label
        textSize = 12f
        setTextColor(if (filled) ink.onFill else TXT)
        typeface = Typeface.DEFAULT_BOLD
        gravity = Gravity.CENTER
        minHeight = dp(48)
        minWidth = dp(48)
        setPadding(dp(12), dp(7), dp(12), dp(7))
        background = bg(if (filled) PROFILE_AICC else BTN_IN, 16, STROKE)
        setOnClickListener { onTap() }
    }

    /** Logo AiC-C + lencana emas PRO: pengganti teks "AiCC Pro". */
    private fun proTitleView(logoDp: Int): LinearLayout = LinearLayout(ctx).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        contentDescription = "AiCC Pro"
        addView(aiccLogoView(ctx, logoDp).apply {
            contentDescription = null
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        })
        addView(TextView(ctx).apply {
            text = "PRO"
            textSize = 10f
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            setTextColor(0xFF1A1206.toInt())
            setPadding(dp(8), dp(2), dp(8), dp(2))
            background = GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                intArrayOf(0xFFFFE082.toInt(), GOLD, AiccColors.NEON_DEEP)
            ).apply { cornerRadius = dp(10).toFloat() }
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { leftMargin = dp(6) }
        })
    }

    /** Judul bagian panel, huruf kapital kecil berjarak, berwarna sesuai tingkat risikonya. */
    private fun section(title: String, tint: Int): TextView = lbl(title.uppercase(), 11f, true, ink.accentText(tint)).apply {
        letterSpacing = 0.12f
        setPadding(dp(4), dp(14), dp(4), dp(2))
        layoutParams = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT
        )
    }

    /**
     * Baris saklar seragam: garis warna di kiri menandai risiko (hijau aman, kuning hati-hati,
     * merah berbahaya, emas Pro), lalu judul + keterangan, lalu tombol saklar.
     */
    private fun settingRow(
        title: String, sub: String, accent: Int, toggle: TextView,
        titleView: View? = null,
        subOut: (TextView) -> Unit = {}
    ): LinearLayout {
        val row = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(10), dp(10), dp(12), dp(10))
            background = bg(BTN, 16, STROKE)
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = dp(6) }
        }
        val strip = View(ctx).apply {
            background = GradientDrawable().apply { setColor(accent); cornerRadius = dp(2).toFloat() }
            layoutParams = LinearLayout.LayoutParams(dp(3), dp(34)).apply { rightMargin = dp(10) }
        }
        val texts = column().apply { layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f) }
        texts.addView(titleView ?: lbl(title, 13f, true))
        val subView = lbl(sub, 12f, false, MUTED)
        subOut(subView)
        texts.addView(subView)
        row.addView(strip)
        row.addView(texts)
        row.addView(toggle)
        return row
    }

    /** Ubah tampilan tombol saklar: oranye saat [on], redup saat mati. */
    private fun setPill(tv: TextView?, on: Boolean, label: String, desc: String) {
        tv ?: return
        tv.text = label
        tv.contentDescription = desc
        tv.background = bg(if (on) (if (tv === proBtn) GOLD_DARK else PROFILE_AICC) else BTN_IN, 16, STROKE)
        tv.setTextColor(if (on) ink.onFill else TXT)
    }

    /** Tombol aksi kecil; beberapa berjajar sama lebar dalam satu baris. */
    private fun miniButton(label: String, onTap: () -> Unit): TextView = TextView(ctx).apply {
        text = stripPictographs(label)
        contentDescription = spokenLabel(label).ifEmpty { null }
        textSize = 12f
        setTextColor(TXT)
        gravity = Gravity.CENTER
        minHeight = dp(48)
        setPadding(dp(6), dp(11), dp(6), dp(11))
        background = bg(BTN, 14, STROKE)
        layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            .apply { setMargins(dp(2), 0, dp(2), 0) }
        setOnClickListener { onTap() }
    }

    /** Kartu isi (judul dan keterangan). Tombol aksi ditambahkan di bawahnya oleh pemanggil. */
    private fun infoCard(title: String, sub: String): LinearLayout = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(dp(12), dp(10), dp(12), dp(10))
        background = bg(BTN, 16, STROKE)
        layoutParams = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT
        ).apply { topMargin = dp(8) }
        addView(lbl(title, 13f, true).apply { contentDescription = spokenLabel(title) })
        addView(lbl(sub, 12f, false, MUTED).apply { contentDescription = spokenLabel(sub) })
    }
}
