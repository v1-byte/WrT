package com.frostbyte.wrt.overlay

import android.Manifest
import android.annotation.SuppressLint
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.ContextThemeWrapper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.core.content.FileProvider
import com.frostbyte.wrt.location.LiveLocationPermission
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException

/**
 * Peta RF Atlas dibuka DI DALAM kolom W-Enggine, dengan header Kembali / Muat ulang / Tutup seperti
 * halaman router ([RouterWebPane]). Isi peta tidak diubah. Yang ditambahkan:
 *  - semua permintaan ke luar domain semu diblokir (font Google, pelacak), karena WRT adalah alat privasi;
 *  - Ekspor JSON/CSV dibagikan lewat lembar Android (berkas sementara di cache, lewat FileProvider);
 *  - Impor data membaca papan klip, karena pemilih berkas tidak bisa dipanggil dari jendela overlay;
 *  - baris kontrol "Mulai ukur" mengisi peta dengan posisi GPS dan sinyal sel nyata dari HP ([LiveRfSampler]),
 *    dikirim ke peta lewat skrip jembatan, tanpa koneksi keluar. Titik dari lokasi tiruan tidak dicatat.
 */
internal class NetMapPane(
    private val ctx: Context,
    private val pal: OverlayTheme.EnginePalette,
    private val density: Float,
    /** Dipanggil saat pengukuran mulai/berhenti; layanan menaikkan atau menurunkan tipe lokasi ([FgsMode]). False = ditolak sistem. */
    private val onMeasuringChanged: (Boolean) -> Boolean = { true },
    private val onClose: () -> Unit,
) {
    private fun dp(v: Int) = (v * density + 0.5f).toInt()
    private val main = Handler(Looper.getMainLooper())
    private val bgColor = Color.parseColor("#07151B")

    val view = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
    private var web: WebView? = null

    // Pengukuran nyata (lihat LiveRfSampler). hideDemo: buang data demo bawaan saat titik nyata masuk.
    private var sampler: LiveRfSampler? = null
    private var measuring = false
    private var hideDemo = true
    private var measureBtn: TextView? = null
    private var demoBtn: TextView? = null
    private var clearBtn: TextView? = null

    // Arah sinyal WiFi (kompas + posisi sumber), lihat EmeFinderPanel.
    private var finderPanel: EmeFinderPanel? = null
    private var finderBtn: TextView? = null

    // Riwayat titik nyata di peta (maks 300, sama dengan skrip jembatan) dan sel yang sudah punya site dari database sel.
    // Dipakai [SiteEstimator]; diisi dari penyimpanan peta sekali per pembukaan supaya pengukuran lintas hari ikut dihitung.
    private val history = ArrayList<JSONObject>()
    private var knownCells: Set<String> = emptySet()
    private var seeded = false
    private var lastLat: Double? = null
    private var lastLon: Double? = null
    private var lastSummary = ""
    private var siteCount = 0
    private var clearArmedAt = 0L
    private val statusLine = TextView(ctx).apply {
        textSize = 11f
        maxLines = 2
        setPadding(dp(12), 0, dp(12), dp(4))
        visibility = View.GONE
    }
    private val error = TextView(ctx).apply {
        gravity = Gravity.CENTER
        textSize = 12.5f
        setPadding(dp(16), dp(16), dp(16), dp(16))
        visibility = View.GONE
    }

    private fun headerButton(label: String, desc: String, onClick: () -> Unit) = TextView(ctx).apply {
        text = label
        textSize = 12f
        typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        gravity = Gravity.CENTER
        minHeight = dp(44)
        minWidth = dp(44)
        setPadding(dp(10), 0, dp(10), 0)
        setTextColor(pal.primary)
        contentDescription = desc
        background = GradientDrawable().apply {
            cornerRadius = dp(14).toFloat()
            setColor(pal.pillFill)
            setStroke(dp(1), pal.pillStroke)
        }
        isClickable = true
        setOnClickListener { onClick() }
    }

    /** Hanya bundle lokal yang dimuat. Navigasi dan permintaan ke host lain dibatalkan. */
    private val client = object : WebViewClient() {
        @Suppress("DEPRECATION")
        override fun shouldOverrideUrlLoading(view: WebView, url: String?): Boolean =
            !NetMapAssets.isBundleHost(Uri.parse(url ?: "").host)

        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
            !NetMapAssets.isBundleHost(request.url.host)

        override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
            // Font Google dan host lain tidak dimuat: WRT tidak boleh membuat koneksi keluar dari sini.
            if (!NetMapAssets.isBundleHost(request.url.host)) return notFound()
            return bundle(request.url.path)
        }

        override fun onPageFinished(view: WebView, url: String?) {
            error.visibility = View.GONE
            view.evaluateJavascript(NetMapAssets.SHIM_JS, null)
        }

        override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
            if (!request.isForMainFrame) return
            error.text = "Peta tidak bisa dimuat. Ketuk ⟳ untuk mencoba lagi."
            error.setTextColor(pal.red)
            error.visibility = View.VISIBLE
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    fun open() {
        val mp = ViewGroup.LayoutParams.MATCH_PARENT
        val wc = ViewGroup.LayoutParams.WRAP_CONTENT

        val header = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8), dp(4), dp(8), dp(4))
        }
        header.addView(headerButton("‹", "Kembali") {
            val w = web
            if (w != null && w.canGoBack()) w.goBack() else onClose()
        })
        header.addView(
            emeLogoView(ctx, 26, cornerDp = 8, padDp = 3),
            LinearLayout.LayoutParams(dp(44), dp(26)).apply { leftMargin = dp(8) },
        )
        header.addView(TextView(ctx).apply {
            text = "SIGNAL FINDER · RF ATLAS"
            setTextColor(pal.orange)
            textSize = 10.5f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            letterSpacing = 0.1f
            gravity = Gravity.CENTER_VERTICAL
            maxLines = 1
        }, LinearLayout.LayoutParams(0, wc, 1f).apply { leftMargin = dp(10) })
        header.addView(headerButton("⟳", "Muat ulang peta") { reload() })
        header.addView(
            headerButton("✕", "Tutup peta jaringan") { onClose() },
            LinearLayout.LayoutParams(wc, wc).apply { leftMargin = dp(6) },
        )
        view.addView(header, LinearLayout.LayoutParams(mp, wc))

        val controls = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8), 0, dp(8), dp(4))
        }
        val mBtn = headerButton("", "Mulai atau hentikan pengukuran sinyal nyata") { toggleMeasure() }
        val dBtn = headerButton("", "Hapus data demo saat titik nyata masuk, ya atau tidak") {
            hideDemo = !hideDemo
            refreshControls()
        }
        measureBtn = mBtn
        demoBtn = dBtn
        controls.addView(mBtn, LinearLayout.LayoutParams(0, wc, 1f))
        controls.addView(dBtn, LinearLayout.LayoutParams(0, wc, 1f).apply { leftMargin = dp(6) })
        val cBtn = headerButton("🗑", "Hapus semua titik ukur nyata dari peta, ketuk dua kali") { clearLive() }
        clearBtn = cBtn
        controls.addView(cBtn, LinearLayout.LayoutParams(wc, wc).apply { leftMargin = dp(6) })
        view.addView(controls, LinearLayout.LayoutParams(mp, wc))

        val finderRow = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(dp(8), 0, dp(8), dp(4))
        }
        val fBtn = headerButton("", "Buka atau tutup pelacak arah sinyal WiFi dengan kompas") { toggleFinder() }
        finderBtn = fBtn
        finderRow.addView(fBtn, LinearLayout.LayoutParams(0, wc, 1f))
        view.addView(finderRow, LinearLayout.LayoutParams(mp, wc))
        statusLine.setTextColor(pal.primary)
        view.addView(statusLine, LinearLayout.LayoutParams(mp, wc))
        val fp = EmeFinderPanel(
            ctx, pal, density,
            onPin = { node -> main.post { pinNode(node) } },
            onNote = { msg -> main.post { showToast(msg) } },
        )
        finderPanel = fp
        view.addView(fp.view, LinearLayout.LayoutParams(mp, wc))
        refreshControls()

        ImportInbox.listener = { r -> main.post { onPicked(r) } }

        val holder = FrameLayout(ctx)
        val w = WebView(ContextThemeWrapper(ctx, android.R.style.Theme_DeviceDefault)).apply {
            setBackgroundColor(bgColor)
            settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true                  // data site/sektor RF Atlas disimpan di localStorage halaman
                allowFileAccess = false
                allowContentAccess = false
                setSupportZoom(false)                     // gestur dipakai untuk memutar dan zoom scene 3D
                useWideViewPort = true
                loadWithOverviewMode = true
                mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
                @Suppress("DEPRECATION") saveFormData = false
            }
            addJavascriptInterface(Bridge(), "WrtBridge")
            webViewClient = client
            loadUrl(NetMapAssets.HOME_URL)
        }
        web = w
        holder.addView(w, FrameLayout.LayoutParams(mp, mp))
        holder.addView(error, FrameLayout.LayoutParams(mp, wc, Gravity.CENTER))
        view.addView(holder, LinearLayout.LayoutParams(mp, 0, 1f))
    }

    fun reload() {
        error.visibility = View.GONE
        web?.let { if (it.url.isNullOrEmpty()) it.loadUrl(NetMapAssets.HOME_URL) else it.reload() }
    }

    /** Lepas WebView sepenuhnya (jendela overlay tidak boleh menahan halaman di latar). */
    fun destroy() {
        ImportInbox.listener = null
        finderPanel?.stop()
        finderPanel = null
        stopMeasure()
        val w = web ?: return
        web = null
        try {
            w.stopLoading()
            w.loadUrl("about:blank")
            (w.parent as? ViewGroup)?.removeView(w)
            w.destroy()
        } catch (_: Exception) {
        }
        view.removeAllViews()
    }

    private fun refreshControls() {
        measureBtn?.apply {
            text = if (measuring) "■ Henti ukur" else "● Mulai ukur"
            setTextColor(if (measuring) pal.red else pal.primary)
        }
        demoBtn?.text = if (hideDemo) "Hapus demo: Ya" else "Hapus demo: Tidak"
        finderBtn?.apply {
            val on = finderPanel?.isOpen == true
            text = if (on) "■ Tutup arah sinyal WiFi" else "🧭 Arah sinyal WiFi"
            setTextColor(if (on) pal.red else 0xFF22D3EE.toInt())
        }
    }

    /** Buka/tutup panel kompas. Butuh izin lokasi presisi (Android memintanya untuk membaca daftar WiFi). */
    private fun toggleFinder() {
        val fp = finderPanel ?: return
        if (fp.isOpen) {
            fp.stop()
            refreshControls()
            return
        }
        val fine = ctx.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val coarse = ctx.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val state = LiveLocationPermission.status(fine, coarse)
        if (!LiveLocationPermission.canMeasure(state)) {
            showToast("Melacak WiFi butuh izin lokasi presisi. WRT terbuka sebentar untuk memintanya; setelah itu ketuk lagi.")
            try {
                ctx.startActivity(LiveLocationPermission.requestIntent(ctx))
            } catch (_: Exception) {
            }
            return
        }
        if (fp.start()) {
            refreshControls()
            showToast("Pegang HP di depan dada lalu putar badan pelan-pelan 360°. Untuk posisi titik, pilih mode Jalan di luar ruangan.")
        }
    }

    /** Tambahkan simpul perkiraan sumber WiFi ke peta tanpa menghapus data lain. */
    private fun pinNode(node: JSONObject) {
        web?.evaluateJavascript(
            "window.__wrtAddNodes ? window.__wrtAddNodes(" + JSONObject.quote(JSONArray().put(node).toString()) + ") : -1;"
        ) { res ->
            main.post {
                val n = res?.trim()?.toIntOrNull() ?: -1
                if (n > 0) {
                    seeded = false
                    showToast("Perkiraan posisi sinyal WiFi ditandai di peta (perkiraan kasar, bukan lokasi pasti).")
                } else showToast("Titik tidak bisa ditambahkan. Muat ulang peta lalu coba lagi.")
            }
        }
    }

    private fun toggleMeasure() {
        if (measuring) {
            stopMeasure()
            showToast("Pengukuran dihentikan. Titik yang sudah masuk tetap ada di peta.")
            return
        }
        val fine = ctx.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val coarse = ctx.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val state = LiveLocationPermission.status(fine, coarse)
        if (!LiveLocationPermission.canMeasure(state)) {
            showToast(
                if (state == LiveLocationPermission.State.APPROXIMATE_ONLY)
                    "Hanya lokasi perkiraan yang diberikan. Pilih lokasi presisi agar data sel bisa dibaca. WRT terbuka sebentar untuk memintanya; setelah itu ketuk Mulai ukur lagi."
                else
                    "Pengukuran butuh izin lokasi presisi. WRT terbuka sebentar untuk memintanya; setelah itu ketuk Mulai ukur lagi."
            )
            try {
                ctx.startActivity(LiveLocationPermission.requestIntent(ctx))
            } catch (_: Exception) {
            }
            return
        }
        val s = LiveRfSampler(
            ctx,
            onRecords = { json -> main.post { pushLive(json) } },
            onNote = { msg -> main.post { showToast(msg) } },
            onStats = { line -> main.post { lastSummary = line; showStatus(composeStatus()) } },
        )
        if (s.start()) {
            sampler = s
            measuring = true
            refreshControls()
            lastSummary = "Menunggu GPS dan sinyal sel…"
            showStatus(composeStatus())
            seedHistory(null)
            // Naikkan layanan ke tipe lokasi supaya pengukuran tetap jalan saat overlay di atas aplikasi lain.
            val bg = onMeasuringChanged(true)
            showToast(
                if (bg) "Mengukur sinyal nyata, juga saat WRT di belakang aplikasi lain. Titik pertama muncul setelah GPS mengunci."
                else FgsMode.DENIED_NOTE
            )
        }
    }

    private fun stopMeasure() {
        sampler?.stop()
        sampler = null
        if (measuring) {
            measuring = false
            refreshControls()
            onMeasuringChanged(false)
        }
        statusLine.visibility = View.GONE
    }

    /** Ringkasan sesi pengukuran di bawah tombol; hanya tampak selama mengukur. */
    private fun showStatus(line: String) {
        if (!measuring) return
        statusLine.text = line
        statusLine.visibility = View.VISIBLE
    }

    /** Hapus titik nyata dari peta. Perlu dua ketukan dalam 4 detik supaya tidak terhapus tak sengaja. */
    private fun clearLive() {
        val now = System.currentTimeMillis()
        if (now - clearArmedAt > 4_000L) {
            clearArmedAt = now
            showToast("Ketuk 🗑 sekali lagi dalam 4 detik untuk menghapus semua titik ukur nyata. Data lain tidak disentuh.")
            return
        }
        clearArmedAt = 0L
        history.clear()
        siteCount = 0
        web?.evaluateJavascript("window.__wrtLiveClear ? window.__wrtLiveClear() : -1;") { r ->
            main.post {
                val n = r?.trim()?.toIntOrNull() ?: -1
                showToast(
                    when {
                        n > 0 -> "$n entri dihapus: titik ukur nyata dan perkiraan site."
                        n == 0 -> "Tidak ada titik ukur nyata di peta."
                        else -> "Titik tidak bisa dihapus. Muat ulang peta lalu coba lagi."
                    }
                )
            }
        }
    }

    /** Ringkasan sampler ditambah jumlah site yang diperkirakan, bila ada. */
    private fun composeStatus(): String =
        if (siteCount > 0) "$lastSummary · $siteCount site diperkirakan" else lastSummary

    private fun decodeJsString(r: String?): String? = try {
        if (r.isNullOrEmpty() || r == "null") null else JSONTokener(r).nextValue() as? String
    } catch (_: Exception) {
        null
    }

    /**
     * Baca titik nyata dan sel ber-site yang sudah tersimpan di peta, sekali per pembukaan. Titik hasil pengukuran
     * hari-hari sebelumnya ikut menentukan perkiraan site. [then] dipanggil setelah selesai (berhasil atau tidak).
     */
    private fun seedHistory(then: (() -> Unit)?) {
        if (seeded) { then?.invoke(); return }
        val w = web ?: run { then?.invoke(); return }
        w.evaluateJavascript("window.__wrtLiveRows ? window.__wrtLiveRows() : null;") { r ->
            main.post {
                val text = decodeJsString(r)
                if (text != null && !seeded) {
                    try {
                        val o = JSONObject(text)
                        val rows = o.optJSONArray("rows") ?: JSONArray()
                        history.clear()
                        for (i in 0 until rows.length()) rows.optJSONObject(i)?.let { history.add(it) }
                        val known = HashSet<String>()
                        val k = o.optJSONArray("known") ?: JSONArray()
                        for (i in 0 until k.length()) known.add(k.optString(i))
                        knownCells = known
                        seeded = true
                    } catch (_: Exception) {
                    }
                }
                then?.invoke()
            }
        }
    }

    private fun iso(ms: Long): String =
        SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US)
            .apply { timeZone = TimeZone.getTimeZone("UTC") }
            .format(Date(ms))

    /**
     * Kirim titik nyata ke peta bersama perkiraan site; skrip jembatan menggabungnya dengan data yang ada
     * (impor RF Atlas mengganti semuanya). Perkiraan site dihitung ulang dari riwayat tiap pengiriman.
     */
    private fun pushLive(json: String) {
        if (!seeded) {
            seedHistory { if (seeded || web != null) pushLive2(json) }
            return
        }
        pushLive2(json)
    }

    private fun pushLive2(json: String) {
        val rows = try { JSONArray(json) } catch (_: Exception) { return }
        val fresh = ArrayList<JSONObject>()
        for (i in 0 until rows.length()) rows.optJSONObject(i)?.let { fresh.add(it) }
        if (fresh.isEmpty()) return
        history.addAll(0, fresh)
        while (history.size > 300) history.removeAt(history.size - 1)
        fresh[0].let { lastLat = it.optDouble("lat"); lastLon = it.optDouble("lon") }
        val sites = try {
            SiteEstimator.estimate(history, knownCells, iso(System.currentTimeMillis()))
        } catch (_: Exception) {
            emptyList()
        }
        siteCount = sites.size
        showStatus(composeStatus())
        web?.evaluateJavascript(
            "window.__wrtLivePush && window.__wrtLivePush(" + JSONObject.quote(json) + ", " + hideDemo + ", " +
                JSONObject.quote(JSONArray(sites).toString()) + ");",
            null,
        )
    }

    private fun bundle(path: String?): WebResourceResponse {
        val rel = NetMapAssets.resolve(path) ?: return notFound()
        val mime = NetMapAssets.mimeFor(rel)
        return try {
            WebResourceResponse(mime, NetMapAssets.encodingFor(mime), ctx.assets.open("${NetMapAssets.ROOT}/$rel"))
        } catch (_: IOException) {
            notFound()
        }
    }

    private fun notFound(): WebResourceResponse =
        WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(ByteArray(0))).apply {
            setStatusCodeAndReasonPhrase(404, "Not Found")
        }

    /**
     * Jembatan dari halaman ke WRT. Metode dipanggil dari thread JavaBridge, jadi pekerjaan UI
     * (Toast, papan klip, lembar berbagi) dipindahkan ke main thread.
     */
    private inner class Bridge {
        @JavascriptInterface
        fun saveFile(name: String?, text: String?) {
            main.post { shareFile(name, text.orEmpty()) }
        }

        @JavascriptInterface
        fun requestImport() {
            main.post { startPicker() }
        }

        @JavascriptInterface
        fun toast(message: String?) {
            main.post { showToast(message.orEmpty()) }
        }
    }

    /** Tulis ekspor ke cache aplikasi lalu buka lembar Simpan/Bagikan Android. Tidak perlu izin penyimpanan. */
    private fun shareFile(name: String?, text: String) {
        try {
            val safe = NetMapAssets.sanitizeFileName(name)
            val dir = File(ctx.cacheDir, "netmap").apply { mkdirs() }
            val file = File(dir, safe).apply { writeText(text, Charsets.UTF_8) }
            val uri = FileProvider.getUriForFile(ctx, ctx.packageName + ".fileprovider", file)
            val send = Intent(Intent.ACTION_SEND).apply {
                type = NetMapAssets.mimeFor(safe)
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            ctx.startActivity(
                Intent.createChooser(send, "Simpan atau bagikan $safe").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (e: Exception) {
            showToast("Ekspor gagal: ${e.javaClass.simpleName}")
        }
    }

    /** Buka pemilih berkas asli lewat activity tembus pandang; bila gagal, jatuh ke papan klip. */
    private fun startPicker() {
        try {
            ctx.startActivity(Intent(ctx, ImportPickerActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: Exception) {
            importFromClipboard()
        }
    }

    /** Hasil pemilih: berkas terbaca, gagal, atau null (dibatalkan). */
    private fun onPicked(r: ImportText.Result?) {
        when (r) {
            null -> showToast("Impor dibatalkan.")
            is ImportText.Result.Fail ->
                if (r.message == ImportText.NO_PICKER) importFromClipboard() else showToast(r.message)
            is ImportText.Result.Ok -> deliverImport(r.text)
        }
    }

    /**
     * Berkas database sel (OpenCelliD) ditambahkan sebagai site tanpa menghapus data peta; data RF Atlas biasa
     * (JSON/CSV) diimpor seperti semula, yang MENGGANTI seluruh dataset.
     */
    private fun deliverImport(text: String) {
        if (CellDbImport.looksLikeCellDb(text)) {
            val p = CellDbImport.parse(text, lastLat, lastLon)
            if (p.rows.isEmpty()) {
                showToast(
                    "Tidak ada sel 3G/4G/5G yang bisa dipakai dari ${p.scanned} baris" +
                        (if (lastLat != null) " dalam ${CellDbImport.DEFAULT_RADIUS_KM.toInt()} km dari titik ukur terakhir" else "") + "."
                )
                return
            }
            val near = if (lastLat != null) ", terdekat dari titik ukur terakhir" else ""
            web?.evaluateJavascript("window.__wrtAddNodes ? window.__wrtAddNodes(" + JSONObject.quote(JSONArray(p.rows).toString()) + ") : -1;") { res ->
                main.post {
                    val n = res?.trim()?.toIntOrNull() ?: -1
                    if (n > 0) {
                        // Sel yang kini punya site dari database tidak diperkirakan lagi.
                        seeded = false
                        showToast("$n menara dari database sel ditambahkan$near" + (if (p.bad > 0) " (${p.bad} baris rusak dilewati)." else "."))
                    } else showToast("Database sel tidak bisa ditambahkan. Muat ulang peta lalu coba lagi.")
                }
            }
            return
        }
        if (text.length > MAX_DATA_CHARS) {
            showToast("Berkas terlalu besar untuk data peta. Untuk database sel, pastikan baris pertama berisi header radio,mcc,net,area,cell,...,lon,lat.")
            return
        }
        web?.evaluateJavascript("window.__wrtDeliver && window.__wrtDeliver(" + JSONObject.quote(text) + ");", null)
    }

    /** Cadangan bila tidak ada pemilih berkas: ambil teks dari papan klip dan kirim ke halaman sebagai berkas impor. */
    private fun importFromClipboard() {
        val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        val text = cm?.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(ctx)?.toString()
        if (text.isNullOrBlank()) {
            showToast("Papan klip kosong. Salin isi berkas CSV atau JSON dulu, lalu ketuk Impor data lagi.")
            return
        }
        deliverImport(text)
    }

    private fun showToast(message: String) {
        Toast.makeText(ctx, message, Toast.LENGTH_LONG).show()
    }

    private companion object {
        /** Batas teks data RF Atlas biasa yang dikirim ke WebView (karakter). */
        const val MAX_DATA_CHARS = 3_000_000
    }
}
