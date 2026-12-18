package com.frostbyte.wrt.overlay

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.view.ContextThemeWrapper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView

/*
 * Halaman router (mis. http://192.168.8.1/html/content.html) dibuka DI DALAM kolom W-Enggine dengan tampilan
 * sendiri: WebView biasa, lalu warna halaman diganti mengikuti tema W-Enggine lewat CSS yang disuntikkan.
 * Isi dan cara kerja halaman router tidak diubah (login, menu, tombol tetap milik router).
 */

/** Warna tema W-Enggine untuk CSS halaman router. Murni: hanya teks, bisa diuji tanpa Android. */
internal object RouterSkin {
    /** "#RRGGBB" dari warna ARGB (alfa dibuang; kartu W-Enggine sedikit transparan, halaman harus buram). */
    fun hex(argb: Int): String = "#%06X".format(argb and 0xFFFFFF)

    fun css(bg: Int, surface: Int, text: Int, muted: Int, accent: Int, line: Int, good: Int, bad: Int): String = """
:root{--wb:${hex(bg)};--ws:${hex(surface)};--wt:${hex(text)};--wm:${hex(muted)};--wa:${hex(accent)};--wl:${hex(line)};--wg:${hex(good)};--wr:${hex(bad)}}
html,body{background:var(--wb)!important;color:var(--wt)!important;font-family:sans-serif!important}
div,span,p,li,label,td,th,dt,dd,h1,h2,h3,h4,h5,legend,section,form,table,ul,ol{color:var(--wt)!important;border-color:var(--wl)!important}
div,table,tr,td,th,ul,li,form,section,header,footer,nav,fieldset{background-color:transparent!important}
.muted,.tip,.note,small,.hint{color:var(--wm)!important}
a,a:visited{color:var(--wa)!important}
input,select,textarea{background:var(--ws)!important;color:var(--wt)!important;border:1px solid var(--wl)!important;border-radius:10px!important;padding:6px 8px!important}
input[type=button],input[type=submit],button,.button_wrapper,a.button,.button{background:var(--wa)!important;background-image:none!important;color:#fff!important;border:0!important;border-radius:12px!important}
input[type=checkbox],input[type=radio]{accent-color:var(--wa)}
hr{border-color:var(--wl)!important}
::selection{background:var(--wa);color:#fff}
""".trimIndent()

    /** JS yang memasang (atau memperbarui) <style id="wrt-skin"> di halaman. Aman dipanggil berulang. */
    fun script(css: String): String {
        val esc = css.replace("\\", "\\\\").replace("'", "\\'").replace("\r", "").replace("\n", "\\n")
        return "(function(){var s=document.getElementById('wrt-skin');if(!s){s=document.createElement('style');" +
            "s.id='wrt-skin';(document.head||document.documentElement).appendChild(s);}s.textContent='$esc';})();"
    }

    /** Hanya host router yang boleh dimuat di panel; tautan keluar diblokir. */
    fun sameHost(url: String?, host: String): Boolean = try {
        val u = java.net.URI(url ?: "")
        (u.scheme == "http" || u.scheme == "https") && u.host == host
    } catch (_: Exception) { false }

    fun homeUrl(host: String) = "http://$host/html/content.html"
}

/** Mengikat proses ke jaringan Wi-Fi selama halaman router terbuka, lalu melepasnya. */
internal object RouterNet {
    private var bound = false

    /** Hanya mengikat bila jaringan bawaan bukan Wi-Fi (mis. WiFi router tanpa internet, data seluler jadi bawaan). */
    fun bindWifi(ctx: Context) {
        try {
            val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val wifi = cm.allNetworks.firstOrNull {
                val c = cm.getNetworkCapabilities(it)
                c != null && !c.hasTransport(NetworkCapabilities.TRANSPORT_VPN) && c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
            } ?: return
            val active = cm.activeNetwork
            if (active != null && active == wifi) return
            bound = cm.bindProcessToNetwork(wifi)
        } catch (_: Exception) {
        }
    }

    fun release(ctx: Context) {
        if (!bound) return
        bound = false
        try {
            (ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager).bindProcessToNetwork(null)
        } catch (_: Exception) {
        }
    }
}

/** Panel halaman router: baris judul (Kembali, Muat ulang, Tutup) + WebView bertema + keterangan galat. */
internal class RouterWebPane(
    private val ctx: Context,
    private val pal: OverlayTheme.EnginePalette,
    private val host: String,
    private val density: Float,
    private val onClose: () -> Unit,
) {
    private fun dp(v: Int) = (v * density + 0.5f).toInt()

    val view = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
    private var web: WebView? = null
    private val progress = ProgressBar(ctx, null, android.R.attr.progressBarStyleHorizontal).apply {
        max = 100
        visibility = View.GONE
        progressTintList = android.content.res.ColorStateList.valueOf(pal.orange)
    }
    private val error = TextView(ctx).apply {
        gravity = Gravity.CENTER
        textSize = 12.5f
        setPadding(dp(16), dp(16), dp(16), dp(16))
        visibility = View.GONE
    }

    private fun skin(): String = RouterSkin.css(
        bg = pal.card or 0xFF000000.toInt(),
        surface = if (pal.dark) 0xFF1B2028.toInt() else 0xFFFFFFFF.toInt(),
        text = pal.primary, muted = pal.muted, accent = pal.orange,
        line = if (pal.dark) 0xFF2E3541.toInt() else 0xFFD9D0C6.toInt(),
        good = pal.good, bad = pal.red,
    )

    private fun inject(v: WebView?) {
        v?.evaluateJavascript(RouterSkin.script(skin()), null)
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

    @SuppressLint("SetJavaScriptEnabled")
    fun open() {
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
            text = "ROUTER  $host"
            setTextColor(pal.orange)
            textSize = 10.5f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            letterSpacing = 0.1f
            gravity = Gravity.CENTER_VERTICAL
            maxLines = 1
        }, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { leftMargin = dp(10) })
        header.addView(headerButton("⟳", "Muat ulang halaman router") { reload() })
        header.addView(headerButton("✕", "Tutup halaman router") { onClose() },
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply { leftMargin = dp(6) })
        view.addView(header, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        view.addView(progress, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(3)))

        val holder = FrameLayout(ctx)
        val w = WebView(ContextThemeWrapper(ctx, android.R.style.Theme_DeviceDefault)).apply {
            setBackgroundColor(pal.card or 0xFF000000.toInt())
            settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                useWideViewPort = true
                loadWithOverviewMode = true
                setSupportZoom(true)
                builtInZoomControls = true
                displayZoomControls = false
                allowFileAccess = false
                allowContentAccess = false
                @Suppress("DEPRECATION") saveFormData = false
                mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            }
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(v: WebView, r: WebResourceRequest): Boolean =
                    !RouterSkin.sameHost(r.url?.toString(), host)      // tautan ke luar router diblokir

                override fun onPageStarted(v: WebView, url: String?, favicon: android.graphics.Bitmap?) {
                    error.visibility = View.GONE
                    this@RouterWebPane.progress.visibility = View.VISIBLE
                }

                override fun onPageFinished(v: WebView, url: String?) {
                    this@RouterWebPane.progress.visibility = View.GONE
                    inject(v)
                }

                override fun onPageCommitVisible(v: WebView, url: String?) = inject(v)

                // Menu router berganti halaman lewat #hash/AJAX: pasang ulang gaya setiap riwayat berubah.
                override fun doUpdateVisitedHistory(v: WebView, url: String?, isReload: Boolean) = inject(v)

                override fun onReceivedError(v: WebView, r: WebResourceRequest, e: WebResourceError) {
                    if (!r.isForMainFrame) return
                    this@RouterWebPane.progress.visibility = View.GONE
                    error.text = "Halaman router tidak bisa dibuka.\nPastikan HP terhubung ke WiFi router itu ($host), lalu ketuk ⟳."
                    error.setTextColor(pal.red)
                    error.visibility = View.VISIBLE
                }
            }
            loadUrl(RouterSkin.homeUrl(host))
        }
        web = w
        holder.addView(w, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        holder.addView(error, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.CENTER))
        view.addView(holder, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
    }

    fun reload() {
        error.visibility = View.GONE
        web?.let { if (it.url.isNullOrEmpty()) it.loadUrl(RouterSkin.homeUrl(host)) else it.reload() }
    }

    /** Lepas WebView sepenuhnya (jendela overlay tidak boleh menahan halaman router di latar). */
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
}
