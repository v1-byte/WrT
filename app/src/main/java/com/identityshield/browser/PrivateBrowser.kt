package com.frostbyte.identityshield.browser

import android.app.AlertDialog
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.os.Bundle
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.webkit.PermissionRequest
import android.webkit.GeolocationPermissions
import android.webkit.SslErrorHandler
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.core.content.ContextCompat
import androidx.webkit.ProxyConfig
import androidx.webkit.ProxyController
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import com.frostbyte.identityshield.audit.ProxyAudit
import com.frostbyte.identityshield.audit.ProxyEndpoint
import com.frostbyte.identityshield.core.PrivacyPolicy
import com.frostbyte.identityshield.core.WebUrlPolicy
import com.frostbyte.identityshield.identity.PrivacySettings
import com.frostbyte.identityshield.location.SystemLocationState
import com.frostbyte.identityshield.profiles.ProfileManager

/** Private browser scoped to this app's WebView. */
class PrivateBrowser : ComponentActivity() {
    private lateinit var web: WebView
    private lateinit var webContainer: FrameLayout
    private lateinit var manager: ProfileManager
    private lateinit var addressBar: EditText
    private lateinit var sessionStatus: TextView
    private lateinit var progress: ProgressBar
    private var scriptHandler: androidx.webkit.ScriptHandler? = null
    private var failureView: TextView? = null
    private var proxyActive = false
    private var pageLoading = false
    private val privacy = PrivacySettings()
    private val locationStateReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == SystemLocationState.ACTION_STATE_CHANGED) syncGeolocationAccess()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        manager = ProfileManager(this)
        web = WebView(this)
        ContextCompat.registerReceiver(
            this,
            locationStateReceiver,
            IntentFilter(SystemLocationState.ACTION_STATE_CHANGED),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
        syncGeolocationAccess()
        webContainer = FrameLayout(this)
        webContainer.addView(web, FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT)

        val page = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12), dp(8), dp(12), dp(8))
        }
        val heading = TextView(this).apply {
            text = "WRT Droid · Sesi WebView privat"
            textSize = 18f
            setPadding(0, dp(4), 0, dp(2))
        }
        page.addView(heading)
        sessionStatus = TextView(this).apply {
            textSize = 12f
            text = "Sesi aktif · hanya WebView WRT; aplikasi lain tidak tercakup"
            setPadding(0, 0, 0, dp(6))
        }
        page.addView(sessionStatus)
        progress = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 100
            visibility = View.GONE
        }
        page.addView(progress, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(3)))

        val addressRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        addressBar = EditText(this).apply {
            hint = "https://alamat-situs"
            singleLine = true
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
            imeOptions = EditorInfo.IME_ACTION_GO
            setSelectAllOnFocus(false)
            setText(intent.getStringExtra("url").orEmpty())
            setOnEditorActionListener { _, actionId, _ ->
                if (actionId == EditorInfo.IME_ACTION_GO) {
                    navigateFromAddressBar()
                    true
                } else false
            }
        }
        addressRow.addView(addressBar, LinearLayout.LayoutParams(0, dp(48), 1f))
        addressRow.addView(Button(this).apply {
            text = "Buka"
            setOnClickListener { navigateFromAddressBar() }
        })
        page.addView(addressRow)

        val controls = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        controls.addView(Button(this).apply {
            text = "‹ Kembali"
            setOnClickListener { if (web.canGoBack()) web.goBack() else updateSessionStatus("Tidak ada halaman sebelumnya") }
        })
        controls.addView(Button(this).apply {
            text = "Maju ›"
            setOnClickListener { if (web.canGoForward()) web.goForward() else updateSessionStatus("Tidak ada halaman berikutnya") }
        })
        controls.addView(Button(this).apply {
            text = "Muat ulang"
            setOnClickListener { web.reload() }
        })
        page.addView(controls)
        page.addView(Button(this).apply {
            text = "Akhiri & hapus sesi"
            setOnClickListener { confirmEndSession() }
        }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        page.addView(webContainer, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        setContentView(page)

        web.webChromeClient = object : WebChromeClient() {
            override fun onPermissionRequest(request: PermissionRequest) = request.deny()
            override fun onGeolocationPermissionsShowPrompt(
                origin: String?, callback: android.webkit.GeolocationPermissions.Callback?
            ) {
                val response = callback ?: return
                if (origin.isNullOrBlank() || !origin.startsWith("https://", ignoreCase = true) ||
                    !SystemLocationState.canShareWithWrtWebView(this@PrivateBrowser)
                ) {
                    response.invoke(origin, false, false)
                    return
                }
                AlertDialog.Builder(this@PrivateBrowser)
                    .setTitle("Bagikan lokasi kustom?")
                    .setMessage("Izinkan $origin membaca lokasi Android saat provider kustom WRT aktif? Android menandai lokasi ini sebagai mock.")
                    .setNegativeButton("Tolak") { _, _ -> response.invoke(origin, false, false) }
                    .setPositiveButton("Izinkan") { _, _ ->
                        val stillAllowed = SystemLocationState.canShareWithWrtWebView(this@PrivateBrowser)
                        response.invoke(origin, stillAllowed, stillAllowed)
                    }
                    .setOnCancelListener { response.invoke(origin, false, false) }
                    .show()
            }

            override fun onProgressChanged(view: WebView, newProgress: Int) {
                progress.progress = newProgress
                progress.visibility = if (newProgress in 1..99) View.VISIBLE else View.GONE
                if (newProgress == 100 && !pageLoading) updateSessionStatus("Halaman selesai dimuat")
            }
        }
        web.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                WebUrlPolicy.normalize(request.url.toString()) == null

            override fun onPageStarted(v: WebView, url: String?, favicon: Bitmap?) {
                pageLoading = true
                url?.let { addressBar.setText(it) }
                updateSessionStatus("Memuat halaman · hanya cakupan WebView WRT")
                val active = manager.active()
                if (scriptHandler == null && active.javaScriptEnabled && !active.blockWebRtc) {
                    v.evaluateJavascript(FingerprintScript.build(active), null)
                }
            }

            override fun onPageFinished(view: WebView, url: String?) {
                pageLoading = false
                url?.let { addressBar.setText(it) }
                updateSessionStatus("Halaman termuat · koneksi masih terlihat oleh situs tujuan")
            }

            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                super.onReceivedError(view, request, error)
                if (request.isForMainFrame || proxyActive) {
                    view.stopLoading()
                    pageLoading = false
                    val detail = if (proxyActive) {
                        "Permintaan gagal saat proxy aktif; tidak ada fallback langsung. Periksa proxy atau situs lalu coba lagi."
                    } else {
                        "Halaman gagal dimuat (kode ${error.errorCode}). Periksa koneksi dan alamat situs."
                    }
                    showFailureMessage(detail)
                }
            }

            override fun onReceivedHttpError(
                view: WebView, request: WebResourceRequest, response: WebResourceResponse
            ) {
                super.onReceivedHttpError(view, request, response)
                if (proxyActive && request.isForMainFrame) {
                    view.stopLoading()
                    pageLoading = false
                    showFailureMessage("Respons HTTP ${response.statusCode} saat proxy aktif. Halaman dihentikan; periksa proxy dan situs. Tidak ada fallback langsung.")
                }
            }

            override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: android.net.http.SslError) {
                handler.cancel()
                if (view.url == error.url) showFailureMessage("Sertifikat TLS tidak valid. Koneksi dibatalkan.")
            }
        }
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                if (web.canGoBack()) web.goBack() else confirmEndSession()
            }
        })
        BrowserBridge.reload = { runOnUiThread { applyProfileAndReload() } }
        applyProfileAndReload(intent.getStringExtra("url"))
    }

    private fun navigateFromAddressBar() {
        val raw = addressBar.text.toString().trim()
        val target = if (raw.startsWith("http://", true) || raw.startsWith("https://", true)) raw else "https://$raw"
        val safe = WebUrlPolicy.normalize(target)
        if (safe == null) {
            showFailureMessage("Alamat harus berupa URL HTTP/HTTPS yang valid, tanpa kredensial di URL.")
            return
        }
        applyProfileAndReload(safe, clearSessionBeforeLoad = false)
    }

    private fun confirmEndSession() {
        AlertDialog.Builder(this)
            .setTitle("Akhiri dan bersihkan sesi?")
            .setMessage("WRT akan menutup WebView dan menghapus cookie, cache, riwayat, data form, serta Web Storage lokal yang dikelola WebView ini. Data yang telah diterima situs tujuan atau disimpan sistem/jaringan tidak dapat dihapus oleh WRT.")
            .setNegativeButton("Batal", null)
            .setPositiveButton("Akhiri sesi") { _, _ ->
                updateSessionStatus("Sesi diakhiri; pembersihan WebView berjalan")
                finish()
            }
            .show()
    }

    private fun applyProfileAndReload(url: String? = null, clearSessionBeforeLoad: Boolean = true) {
        val p = manager.active().sanitized()
        val target = url ?: web.url ?: intent.getStringExtra("url")
        val safeTarget = target?.let { WebUrlPolicy.normalize(it) }
        if (safeTarget == null) {
            showFailureMessage("Alamat harus berupa URL http:// atau https:// dengan host yang valid.")
            return
        }
        if (p.proxy.isNotBlank() && ProxyEndpoint.parse(p.proxy) == null) {
            showFailureMessage("Format proxy tidak valid. Gunakan host:port atau [IPv6]:port; halaman tidak dimuat langsung.")
            return
        }
        failureView?.visibility = View.GONE
        web.visibility = View.VISIBLE
        WebViewSettings.apply(
            web,
            p,
            privacy,
            geolocationEnabled = SystemLocationState.canShareWithWrtWebView(this)
        )
        scriptHandler?.remove()
        scriptHandler = null
        val documentStartSupported = WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)
        if (documentStartSupported) {
            scriptHandler = WebViewCompat.addDocumentStartJavaScript(web, FingerprintScript.build(p), setOf("*"))
        } else if (p.blockWebRtc && p.javaScriptEnabled) {
            web.settings.javaScriptEnabled = false
        }
        applyProxy(p.proxy) { ready ->
            if (!ready) {
                proxyActive = false
                showProxyFailure()
            } else if (p.proxy.isBlank()) {
                proxyActive = false
                loadTarget(safeTarget, clearSessionBeforeLoad)
            } else {
                proxyActive = true
                ProxyAudit.fetchPublicIp(p.proxy) { result ->
                    runOnUiThread {
                        if (isFinishing || isDestroyed) return@runOnUiThread
                        if (result.startsWith("IP keluar via proxy:")) loadTarget(safeTarget, clearSessionBeforeLoad)
                        else {
                            web.stopLoading()
                            showFailureMessage("Tes koneksi/proxy gagal. Halaman tidak dimuat. $result")
                        }
                    }
                }
            }
        }
    }

    private fun loadTarget(target: String, clearSessionBeforeLoad: Boolean) {
        val load = {
            if (!isFinishing && !isDestroyed) {
                web.visibility = View.VISIBLE
                failureView?.visibility = View.GONE
                web.loadUrl(target)
            }
        }
        if (clearSessionBeforeLoad) WebViewSettings.clearAll(web, load) else load()
    }

    private fun applyProxy(proxy: String, onReady: (Boolean) -> Unit) {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
            onReady(proxy.isBlank())
            return
        }
        val ctl = ProxyController.getInstance()
        val executor = ContextCompat.getMainExecutor(this)
        try {
            if (proxy.isBlank()) ctl.clearProxyOverride(executor) { onReady(true) }
            else ctl.setProxyOverride(ProxyConfig.Builder().addProxyRule(proxy).build(), executor) { onReady(true) }
        } catch (_: IllegalArgumentException) {
            onReady(false)
        } catch (_: UnsupportedOperationException) {
            onReady(proxy.isBlank())
        }
    }

    private fun showProxyFailure() = showFailureMessage(
        "Proxy tidak didukung atau tidak dapat dipasang. Halaman tidak dimuat langsung. Periksa endpoint dan versi Android System WebView."
    )

    private fun showFailureMessage(message: String) {
        pageLoading = false
        web.visibility = View.GONE
        val panel = failureView ?: TextView(this).also {
            it.textSize = 16f
            it.setPadding(dp(24), dp(36), dp(24), dp(24))
            failureView = it
            webContainer.addView(it, ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
        panel.text = message
        panel.visibility = View.VISIBLE
        updateSessionStatus("Halaman tidak dimuat · periksa pesan di bawah")
    }

    private fun updateSessionStatus(message: String) {
        if (::sessionStatus.isInitialized) sessionStatus.text = "Sesi WRT aktif · $message"
    }

    private fun syncGeolocationAccess() {
        if (!::web.isInitialized) return
        val allowed = SystemLocationState.canShareWithWrtWebView(this)
        web.settings.setGeolocationEnabled(allowed)
        if (!allowed) GeolocationPermissions.getInstance().clearAll()
    }

    override fun onResume() {
        super.onResume()
        syncGeolocationAccess()
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()

    override fun onDestroy() {
        BrowserBridge.reload = null
        runCatching { unregisterReceiver(locationStateReceiver) }
        if (PrivacyPolicy.CLEAR_SESSION_ON_EXIT) WebViewSettings.clearAll(web)
        if (WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
            runCatching {
                ProxyController.getInstance().clearProxyOverride(ContextCompat.getMainExecutor(this)) {}
            }
        }
        web.stopLoading()
        web.destroy()
        super.onDestroy()
    }
}
