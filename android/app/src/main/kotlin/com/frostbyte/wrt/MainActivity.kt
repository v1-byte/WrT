package com.frostbyte.wrt

import android.content.Intent
import android.net.Uri
import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.content.ContextCompat
import com.frostbyte.wrt.location.MockLocationService
import com.frostbyte.wrt.location.MockLocationState
import com.frostbyte.wrt.overlay.OverlayService
import com.frostbyte.wrt.overlay.OverlayState
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import androidx.webkit.ProxyConfig
import androidx.webkit.ProxyController
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.frostbyte.wrt/native"
    private var channel: MethodChannel? = null
    private var pendingShared: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Android 13+: notifikasi foreground service (mock location) butuh izin runtime.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7001)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel = ch
        pendingShared = extractSharedUrl(intent)
        ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "startMockLocation" -> {
                        val lat = call.argument<Double>("lat") ?: 0.0
                        val lng = call.argument<Double>("lng") ?: 0.0
                        val acc = call.argument<Double>("accuracy") ?: 10.0
                        val i = Intent(this, MockLocationService::class.java)
                            .putExtra(MockLocationService.EXTRA_LAT, lat)
                            .putExtra(MockLocationService.EXTRA_LNG, lng)
                            .putExtra(MockLocationService.EXTRA_ACC, acc.toFloat())
                        try {
                            ContextCompat.startForegroundService(this, i)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("MOCK_START", e.message, null)
                        }
                    }
                    "stopMockLocation" -> {
                        val i = Intent(this, MockLocationService::class.java)
                            .setAction(MockLocationService.ACTION_STOP)
                        startService(i)
                        result.success(true)
                    }
                    "mockLocationStatus" -> {
                        result.success(MockLocationState.snapshot(this))
                    }
                    "canDrawOverlays" -> {
                        result.success(Settings.canDrawOverlays(this))
                    }
                    "requestOverlayPermission" -> {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                            Uri.parse("package:$packageName")
                        )
                        startActivity(intent)
                        result.success(true)
                    }
                    "startOverlay" -> {
                        if (!Settings.canDrawOverlays(this)) {
                            result.error("NO_PERMISSION", "Overlay permission required", null)
                            return@setMethodCallHandler
                        }
                        val lines = call.argument<String>("lines") ?: ""
                        val i = Intent(this, OverlayService::class.java)
                            .setAction(OverlayService.ACTION_UPDATE)
                            .putExtra(OverlayService.EXTRA_LINES, lines)
                        try {
                            ContextCompat.startForegroundService(this, i)
                        } catch (e: Exception) {
                            result.error("OVERLAY_START", e.message, null)
                            return@setMethodCallHandler
                        }
                        result.success(true)
                    }
                    "updateOverlay" -> {
                        val lines = call.argument<String>("lines") ?: ""
                        val i = Intent(this, OverlayService::class.java)
                            .setAction(OverlayService.ACTION_UPDATE)
                            .putExtra(OverlayService.EXTRA_LINES, lines)
                        try {
                            ContextCompat.startForegroundService(this, i)
                        } catch (e: Exception) {
                            result.error("OVERLAY_START", e.message, null)
                            return@setMethodCallHandler
                        }
                        result.success(true)
                    }
                    "networkStatus" -> {
                        result.success(networkSnapshot())
                    }
                    "stopOverlay" -> {
                        val i = Intent(this, OverlayService::class.java)
                            .setAction(OverlayService.ACTION_STOP)
                        startService(i)
                        result.success(true)
                    }
                    "overlayStatus" -> {
                        result.success(mapOf("active" to OverlayState.isActive(this)))
                    }
                    "openDeveloperSettings" -> {
                        try {
                            startActivity(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS))
                        } catch (_: Exception) {
                            startActivity(Intent(Settings.ACTION_SETTINGS))
                        }
                        result.success(true)
                    }
                    "openAppSettings" -> {
                        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                            .setData(Uri.parse("package:$packageName"))
                        startActivity(intent)
                        result.success(true)
                    }
                    "openNetworkSettings" -> {
                        try {
                            startActivity(Intent(Settings.ACTION_WIRELESS_SETTINGS))
                        } catch (_: Exception) {
                            startActivity(Intent(Settings.ACTION_SETTINGS))
                        }
                        result.success(true)
                    }
                    "webViewInfo" -> {
                        val pkg = try {
                            WebViewCompat.getCurrentWebViewPackage(this)
                        } catch (_: Exception) {
                            null
                        }
                        result.success(
                            mapOf(
                                "package" to pkg?.packageName,
                                "version" to pkg?.versionName,
                                "proxySupported" to WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)
                            )
                        )
                    }
                    "getInitialSharedUrl" -> {
                        val u = pendingShared
                        pendingShared = null
                        result.success(u)
                    }
                    "setWebProxy" -> {
                        val proxy = call.argument<String>("proxy") ?: ""
                        if (proxy.isBlank() || !WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
                            result.success(false)
                        } else {
                            try {
                                val cfg = ProxyConfig.Builder().addProxyRule(proxy.trim()).build()
                                ProxyController.getInstance()
                                    .setProxyOverride(cfg, ContextCompat.getMainExecutor(this)) {
                                        result.success(true)
                                    }
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    "clearWebProxy" -> {
                        if (!WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
                            result.success(true)
                        } else {
                            try {
                                ProxyController.getInstance()
                                    .clearProxyOverride(ContextCompat.getMainExecutor(this)) {
                                        result.success(true)
                                    }
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun networkSnapshot(): Map<String, Any?> {
        return try {
            val cm = getSystemService(CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
            val n = cm.activeNetwork
            if (n == null) return mapOf("online" to false, "type" to "none", "label" to "Tidak ada jaringan")
            val caps = cm.getNetworkCapabilities(n)
            val type = when {
                caps == null -> "unknown"
                caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
                caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
                else -> "other"
            }
            val down = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.Q)
                caps?.linkDownstreamBandwidthKbps ?: 0 else 0
            val validated = caps?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
            mapOf(
                "online" to validated,
                "type" to type,
                "downKbps" to down,
                "label" to when (type) {
                    "wifi" -> "Wi‑Fi"
                    "cellular" -> "Seluler"
                    else -> type
                }
            )
        } catch (e: Exception) {
            mapOf("online" to false, "type" to "error", "label" to (e.message ?: "error"))
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val u = extractSharedUrl(intent)
        if (u != null) {
            val ch = channel
            if (ch != null) ch.invokeMethod("onSharedUrl", u) else pendingShared = u
        }
    }

    /** URL dari Share (text/plain) atau tautan http(s) yang dibuka dengan WRT. */
    private fun extractSharedUrl(i: Intent?): String? {
        if (i == null) return null
        val raw = when (i.action) {
            Intent.ACTION_SEND -> i.getStringExtra(Intent.EXTRA_TEXT)
            Intent.ACTION_VIEW -> i.dataString
            else -> null
        } ?: return null
        return Regex("https?://\\S+").find(raw)?.value
    }
}
