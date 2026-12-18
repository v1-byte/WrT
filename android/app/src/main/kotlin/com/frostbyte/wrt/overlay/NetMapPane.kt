package com.frostbyte.wrt.overlay

import android.annotation.SuppressLint
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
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
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException

/**
 * Peta RF Atlas dibuka DI DALAM kolom W-Enggine, dengan header Kembali / Muat ulang / Tutup seperti
 * halaman router ([RouterWebPane]). Isi peta tidak diubah. Yang ditambahkan:
 *  - semua permintaan ke luar domain semu diblokir (font Google, pelacak), karena WRT adalah alat privasi;
 *  - Ekspor JSON/CSV dibagikan lewat lembar Android (berkas sementara di cache, lewat FileProvider);
 *  - Impor data membaca papan klip, karena pemilih berkas tidak bisa dipanggil dari jendela overlay.
 */
internal class NetMapPane(
    private val ctx: Context,
    private val pal: OverlayTheme.EnginePalette,
    private val density: Float,
    private val onClose: () -> Unit,
) {
    private fun dp(v: Int) = (v * density + 0.5f).toInt()
    private val main = Handler(Looper.getMainLooper())
    private val bgColor = Color.parseColor("#07151B")

    val view = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
    private var web: WebView? = null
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
        header.addView(TextView(ctx).apply {
            text = "ENGINE MAPPING EDGE · RF ATLAS"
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
            main.post { importFromClipboard() }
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

    /** Ambil teks dari papan klip dan kirim ke halaman sebagai berkas impor. */
    private fun importFromClipboard() {
        val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        val text = cm?.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(ctx)?.toString()
        if (text.isNullOrBlank()) {
            showToast("Papan klip kosong. Salin isi berkas CSV atau JSON dulu, lalu ketuk Impor data lagi.")
            return
        }
        web?.evaluateJavascript(
            "window.__wrtDeliver && window.__wrtDeliver(" + JSONObject.quote(text) + ");",
            null,
        )
    }

    private fun showToast(message: String) {
        Toast.makeText(ctx, message, Toast.LENGTH_LONG).show()
    }
}
