package com.frostbyte.wrt

import android.content.Intent
import android.net.Uri
import android.net.VpnService
import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.content.ComponentName
import android.graphics.drawable.Icon
import android.os.PowerManager
import android.view.WindowManager
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.frostbyte.wrt.location.MockTileService
import com.frostbyte.wrt.location.MockLocationService
import com.frostbyte.wrt.location.MockLocationState
import com.frostbyte.wrt.overlay.OverlayService
import com.frostbyte.wrt.overlay.OverlayState
import com.frostbyte.wrt.vpn.WrtVpnService
import com.frostbyte.wrt.vpn.WrtVpnState
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import androidx.webkit.ProxyConfig
import androidx.webkit.ProxyController
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "com.frostbyte.wrt/native"
    private var channel: MethodChannel? = null
    private var pendingShared: String? = null
    private var pendingFloatAction: String? = null
    private var pendingVpnResult: MethodChannel.Result? = null
    private val reqVpn = 7002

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
        pendingFloatAction = intent?.getStringExtra(OverlayService.EXTRA_FLOAT_ACTION)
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
                    "getInitialFloatAction" -> {
                        val a = pendingFloatAction
                        pendingFloatAction = null
                        result.success(a)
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
                                "proxySupported" to WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE),
                                "documentStartSupported" to WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)
                            )
                        )
                    }
                    "readinessStatus" -> {
                        val dev = try {
                            Settings.Global.getInt(
                                contentResolver, Settings.Global.DEVELOPMENT_SETTINGS_ENABLED, 0
                            ) == 1
                        } catch (_: Exception) {
                            false
                        }
                        val battery = try {
                            val pm = getSystemService(POWER_SERVICE) as PowerManager
                            pm.isIgnoringBatteryOptimizations(packageName)
                        } catch (_: Exception) {
                            false
                        }
                        result.success(
                            mapOf(
                                "sdk" to Build.VERSION.SDK_INT,
                                "devOptions" to dev,
                                "appSelected" to MockLocationState.isMockApp(this),
                                "notifications" to NotificationManagerCompat.from(this).areNotificationsEnabled(),
                                "batteryExempt" to battery,
                                "overlay" to Settings.canDrawOverlays(this),
                                "proxySupported" to WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)
                            )
                        )
                    }
                    "openNotificationSettings" -> {
                        val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        try {
                            startActivity(intent)
                        } catch (_: Exception) {
                            startActivity(
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                                    .setData(Uri.parse("package:$packageName"))
                            )
                        }
                        result.success(true)
                    }
                    "requestIgnoreBattery" -> {
                        try {
                            startActivity(
                                Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                                    .setData(Uri.parse("package:$packageName"))
                            )
                        } catch (_: Exception) {
                            try {
                                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                            } catch (_: Exception) {
                                startActivity(Intent(Settings.ACTION_SETTINGS))
                            }
                        }
                        result.success(true)
                    }
                    "dnsInfo" -> {
                        result.success(dnsSnapshot())
                    }
                    "setSecureScreen" -> {
                        val on = call.argument<Boolean>("on") ?: false
                        if (on) {
                            window.setFlags(
                                WindowManager.LayoutParams.FLAG_SECURE,
                                WindowManager.LayoutParams.FLAG_SECURE
                            )
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(true)
                    }
                    "requestAddTile" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                            result.success(false)
                        } else {
                            try {
                                val sbm = getSystemService(android.app.StatusBarManager::class.java)
                                sbm.requestAddTileService(
                                    ComponentName(this, MockTileService::class.java),
                                    "Lokasi WRT",
                                    Icon.createWithResource(this, R.drawable.ic_stat_wrt),
                                    ContextCompat.getMainExecutor(this)
                                ) { code -> result.success(code == 1 || code == 2) }
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    "canInstallApks" -> {
                        result.success(
                            Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                                packageManager.canRequestPackageInstalls()
                        )
                    }
                    "openInstallSettings" -> {
                        try {
                            startActivity(
                                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES)
                                    .setData(Uri.parse("package:$packageName"))
                            )
                        } catch (_: Exception) {
                            startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS))
                        }
                        result.success(true)
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        val f = path?.let { java.io.File(it) }
                        // Hanya berkas di cache aplikasi yang boleh dipasang.
                        if (f == null || !f.isFile || !f.canonicalPath.startsWith(cacheDir.canonicalPath)) {
                            result.error("bad_path", "Berkas APK tidak valid", null)
                        } else {
                            try {
                                val uri = androidx.core.content.FileProvider.getUriForFile(
                                    this, "$packageName.fileprovider", f
                                )
                                startActivity(
                                    Intent(Intent.ACTION_VIEW)
                                        .setDataAndType(uri, "application/vnd.android.package-archive")
                                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                                )
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("install_failed", e.message, null)
                            }
                        }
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
                    "vpnPrepare" -> {
                        // Dialog izin VPN sistem; true bila sudah/akan diberikan.
                        val i = VpnService.prepare(this)
                        if (i == null) {
                            result.success(true)
                        } else if (pendingVpnResult != null) {
                            result.error("busy", "Permintaan izin VPN masih berjalan", null)
                        } else {
                            pendingVpnResult = result
                            try {
                                @Suppress("DEPRECATION")
                                startActivityForResult(i, reqVpn)
                            } catch (e: Exception) {
                                pendingVpnResult = null
                                result.error("VPN_PREPARE", e.message, null)
                            }
                        }
                    }
                    "vpnStart" -> {
                        if (VpnService.prepare(this) != null) {
                            result.error("NO_PERMISSION", "Izin VPN belum diberikan", null)
                        } else {
                            val dns = call.argument<List<String>>("dns") ?: emptyList()
                            val i = Intent(this, WrtVpnService::class.java)
                                .setAction(WrtVpnService.ACTION_START)
                                .putStringArrayListExtra(WrtVpnService.EXTRA_DNS, ArrayList(dns))
                                .putExtra(WrtVpnService.EXTRA_PROXY_HOST, call.argument<String>("proxyHost") ?: "")
                                .putExtra(WrtVpnService.EXTRA_PROXY_PORT, call.argument<Int>("proxyPort") ?: 0)
                                .putExtra(WrtVpnService.EXTRA_FULL_TUNNEL, call.argument<Boolean>("fullTunnel") ?: false)
                                .putExtra(WrtVpnService.EXTRA_PROXY_USERNAME, call.argument<String>("proxyUsername") ?: "")
                                .putExtra(WrtVpnService.EXTRA_PROXY_PASSWORD, call.argument<String>("proxyPassword") ?: "")
                            try {
                                ContextCompat.startForegroundService(this, i)
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("VPN_START", e.message, null)
                            }
                        }
                    }
                    "vpnStop" -> {
                        val i = Intent(this, WrtVpnService::class.java)
                            .setAction(WrtVpnService.ACTION_STOP)
                        try {
                            startService(i)
                        } catch (_: Exception) {
                        }
                        result.success(true)
                    }
                    "vpnStatus" -> {
                        result.success(WrtVpnState.snapshot())
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Server DNS jaringan aktif + status Private DNS (DNS-over-TLS). */
    private fun dnsSnapshot(): Map<String, Any?> {
        return try {
            val cm = getSystemService(CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
            val tz = java.util.TimeZone.getDefault().id
            val n = cm.activeNetwork ?: return mapOf("known" to false, "deviceTimezone" to tz)
            val lp = cm.getLinkProperties(n) ?: return mapOf("known" to false, "deviceTimezone" to tz)
            val servers = lp.dnsServers.mapNotNull { it.hostAddress }
            val privActive = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) lp.isPrivateDnsActive else false
            val privName = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) lp.privateDnsServerName else null
            mapOf(
                "known" to true,
                "deviceTimezone" to tz,
                "servers" to servers,
                "privateDnsActive" to privActive,
                "privateDnsHost" to privName
            )
        } catch (e: Exception) {
            mapOf("known" to false, "deviceTimezone" to java.util.TimeZone.getDefault().id)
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

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == reqVpn) {
            pendingVpnResult?.success(resultCode == RESULT_OK)
            pendingVpnResult = null
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onResume() {
        super.onResume()
        // Saat WRT di depan, panel yang diminta pengguna langsung dihidupkan lagi.
        OverlayService.ensureRunning(this)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val u = extractSharedUrl(intent)
        if (u != null) {
            val ch = channel
            if (ch != null) ch.invokeMethod("onSharedUrl", u) else pendingShared = u
        }
        val fa = intent.getStringExtra(OverlayService.EXTRA_FLOAT_ACTION)
        if (fa != null) channel?.invokeMethod("onFloatAction", fa)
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
