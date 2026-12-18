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
import com.frostbyte.wrt.location.LiveLocationPermission
import com.frostbyte.wrt.location.MockTileService
import com.frostbyte.wrt.location.MockLocationService
import com.frostbyte.wrt.location.MockLocationState
import com.frostbyte.wrt.access.WrtAccessibilityService
import com.frostbyte.wrt.overlay.AiPrefs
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
    private val reqDownloadStorage = 7003
    private var pendingDownloadPermission: MethodChannel.Result? = null
    private var pendingLocationPermission: MethodChannel.Result? = null
    private var locationRequestFromOverlay = false
    private var locationIntentPending = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Android 13+: notifikasi foreground service (mock location) butuh izin runtime.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7001)
        }
        noteLocationIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel = ch
        NativeEvents.channel = ch
        pendingShared = extractSharedUrl(intent)
        pendingFloatAction = intent?.getStringExtra(OverlayService.EXTRA_FLOAT_ACTION)
        ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "apkPath" -> {
                        val pkg = call.argument<String>("package") ?: ""
                        try {
                            result.success(packageManager.getApplicationInfo(pkg, 0).sourceDir)
                        } catch (e: Exception) {
                            result.success(null)
                        }
                    }
                    "apkPaths" -> {
                        val pkg = call.argument<String>("package") ?: ""
                        try {
                            val info = packageManager.getApplicationInfo(pkg, 0)
                            val list = arrayListOf(info.sourceDir)
                            info.splitSourceDirs?.let { list.addAll(it) }
                            result.success(list)
                        } catch (e: Exception) {
                            result.success(null)
                        }
                    }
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
                    "openAppDetails" -> {
                        startActivity(
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:$packageName")
                            )
                        )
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
                    "setOverlayDevice" -> {
                        // Nama perangkat kustom untuk badge W Engine; dibaca service tiap detik.
                        OverlayState.setDeviceName(this, call.argument<String>("name") ?: "")
                        result.success(true)
                    }
                    "setAiConfig" -> {
                        AiPrefs.setConfig(
                            this,
                            call.argument<Boolean>("enabled") ?: true,
                            call.argument<Boolean>("readScreen") ?: true,
                            call.argument<String>("key") ?: "",
                            call.argument<String>("model") ?: "",
                            call.argument<String>("provider") ?: "openai",
                            call.argument<String>("workerEndpoint") ?: "",
                            call.argument<String>("fallbackProvider") ?: "",
                            call.argument<String>("fallbackKey") ?: "",
                            call.argument<String>("fallbackModel") ?: ""
                        )
                        result.success(true)
                    }
                    "setRouterConfig" -> {
                        // password: tidak dikirim = biarkan yang tersimpan; "" = hapus.
                        AiPrefs.setRouter(
                            this,
                            call.argument<String>("host") ?: "",
                            call.argument<String>("user") ?: "",
                            if (call.hasArgument("password")) call.argument<String>("password") ?: "" else null
                        )
                        result.success(true)
                    }
                    "routerConfig" -> {
                        result.success(
                            mapOf(
                                "host" to AiPrefs.routerHost(this),
                                "user" to AiPrefs.routerUser(this),
                                "hasPassword" to AiPrefs.hasRouterPassword(this),
                            )
                        )
                    }
                    "setAiAgent" -> {
                        AiPrefs.setAgent(
                            this,
                            call.argument<Boolean>("agent") ?: false,
                            call.argument<Boolean>("auto") ?: false,
                            call.argument<Boolean>("settings") ?: false
                        )
                        result.success(true)
                    }
                    "setAiEnabled" -> {
                        AiPrefs.setEnabled(this, call.argument<Boolean>("enabled") ?: true)
                        result.success(true)
                    }
                    "setAiReadScreen" -> {
                        AiPrefs.setReadScreen(this, call.argument<Boolean>("on") ?: true)
                        result.success(true)
                    }
                    "setAicc" -> {
                        val on = call.argument<Boolean>("on") ?: false
                        AiPrefs.setAicc(this, on)
                        // Mematikan AICC menghentikan agen yang berjalan dari overlay juga.
                        if (!on) com.frostbyte.wrt.overlay.AgentControl.stopAll()
                        result.success(on)
                    }
                    "overlayTheme" -> {
                        result.success(AiPrefs.overlayTheme(this))
                    }
                    "setOverlayTheme" -> {
                        // Kapsul W-Enggine yang sedang tampil mengikutinya dalam satu detik (OverlayService.tick).
                        AiPrefs.setOverlayTheme(this, call.argument<String>("mode") ?: "wrt")
                        result.success(AiPrefs.overlayTheme(this))
                    }
                    "particleMode" -> {
                        result.success(AiPrefs.particleMode(this))
                    }
                    "setParticleMode" -> {
                        // Kolom W-Enggine yang terbuka mengikutinya dalam satu detik (OverlayService.refreshBadge).
                        AiPrefs.setParticleMode(this, call.argument<String>("mode") ?: "full")
                        result.success(AiPrefs.particleMode(this))
                    }
                    "openAicc" -> {
                        // Profil AICC (kendali agen, dikunci PIN) hidup di overlay native; buka dari sana.
                        result.success(OverlayService.requestOpenAicc())
                    }
                    "aiState" -> {
                        result.success(
                            mapOf(
                                "enabled" to AiPrefs.enabled(this),
                                "readScreen" to AiPrefs.readScreen(this),
                                "aicc" to AiPrefs.aicc(this),
                                "agent" to AiPrefs.agent(this),
                                "agentSettings" to AiPrefs.agentSettings(this),
                                // Mode otomatis dan Pro bisa diubah dari menu native; Flutter ikut membaca
                                // supaya tidak memakai salinan lama (dan tidak menimpanya lewat pushAiConfig).
                                "agentAuto" to AiPrefs.agentAuto(this),
                                "pro" to AiPrefs.pro(this),
                                "overlayTheme" to AiPrefs.overlayTheme(this),
                                "accessibility" to WrtAccessibilityService.isEnabled(this),
                                "overlay" to OverlayService.alive
                            )
                        )
                    }
                    "a11yShortcut" -> {
                        // Kapsul "WRT" di tepi layar = pintasan tombol Aksesibilitas. Coba buang; bila tidak
                        // diizinkan sistem, Flutter mengarahkan pengguna ke Pengaturan Aksesibilitas.
                        val had = WrtAccessibilityService.hasFloatingShortcut(this)
                        val removed = had && WrtAccessibilityService.removeFloatingShortcut(this)
                        result.success(mapOf("present" to had, "removed" to removed))
                    }
                    "openAccessibilitySettings" -> {
                        WrtAccessibilityService.openSettings(this)
                        result.success(true)
                    }
                    "networkStatus" -> {
                        result.success(networkSnapshot())
                    }
                    "trafficCounters" -> {
                        result.success(mapOf("rx" to android.net.TrafficStats.getTotalRxBytes(), "tx" to android.net.TrafficStats.getTotalTxBytes()))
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
                    "locationPermissionStatus" -> {
                        val fine = hasPermission(Manifest.permission.ACCESS_FINE_LOCATION)
                        val coarse = hasPermission(Manifest.permission.ACCESS_COARSE_LOCATION)
                        result.success(
                            LiveLocationPermission.toMap(LiveLocationPermission.status(fine, coarse), fine, coarse)
                        )
                    }
                    "requestLocationPermission" -> {
                        requestLocationPermission(result)
                    }
                    "requestDownloadPermission" -> {
                        if (Build.VERSION.SDK_INT > Build.VERSION_CODES.P ||
                            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
                        ) {
                            result.success(true)
                        } else {
                            pendingDownloadPermission = result
                            requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), reqDownloadStorage)
                        }
                    }
                    "enqueueMediaDownload" -> {
                        val rawUrl = call.argument<String>("url") ?: ""
                        val uri = try { Uri.parse(rawUrl) } catch (_: Exception) { null }
                        if (uri == null || (uri.scheme != "https" && uri.scheme != "http") || uri.host.isNullOrBlank()) {
                            result.error("bad_url", "Hanya tautan media HTTP/HTTPS yang didukung.", null)
                        } else if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P &&
                            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED
                        ) {
                            result.error("no_storage_permission", "Izin penyimpanan belum diberikan.", null)
                        } else {
                            try {
                                val manager = getSystemService(DOWNLOAD_SERVICE) as android.app.DownloadManager
                                val proposed = call.argument<String>("filename")?.takeIf { it.isNotBlank() }
                                    ?: uri.lastPathSegment?.takeIf { it.isNotBlank() }
                                    ?: "media_${System.currentTimeMillis()}"
                                val safeName = proposed.substringAfterLast('/').substringAfterLast('\\')
                                    .replace(Regex("[^A-Za-z0-9._-]"), "_").take(120).ifBlank { "media_${System.currentTimeMillis()}" }
                                val request = android.app.DownloadManager.Request(uri)
                                    .setTitle(safeName)
                                    .setDescription("Diunduh oleh WRT")
                                    .setNotificationVisibility(android.app.DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                                    .setDestinationInExternalPublicDir(android.os.Environment.DIRECTORY_DOWNLOADS, safeName)
                                    .setAllowedOverRoaming(false)
                                call.argument<String>("mimeType")?.takeIf { it.contains("/") }?.let { request.setMimeType(it) }
                                call.argument<String>("userAgent")?.takeIf { it.isNotBlank() }?.let { request.addRequestHeader("User-Agent", it) }
                                call.argument<String>("referer")?.takeIf { it.startsWith("https://") || it.startsWith("http://") }?.let { request.addRequestHeader("Referer", it) }
                                call.argument<String>("cookie")?.takeIf { it.isNotBlank() }?.let { request.addRequestHeader("Cookie", it) }
                                result.success(manager.enqueue(request))
                            } catch (e: Exception) {
                                result.error("download_failed", e.message ?: "Tidak dapat memulai unduhan.", null)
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

    @Deprecated("Deprecated in Android")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == reqDownloadStorage) {
            pendingDownloadPermission?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            pendingDownloadPermission = null
        }
        if (requestCode == LiveLocationPermission.REQUEST_CODE) {
            val fine = hasPermission(Manifest.permission.ACCESS_FINE_LOCATION)
            val coarse = hasPermission(Manifest.permission.ACCESS_COARSE_LOCATION)
            // grantResults kosong = dialog dibatalkan sistem (mis. bentrok dengan dialog lain), bukan penolakan.
            val state = if (grantResults.isEmpty()) {
                LiveLocationPermission.status(fine, coarse)
            } else {
                LiveLocationPermission.afterRequest(
                    fine, coarse, shouldShowRequestPermissionRationale(Manifest.permission.ACCESS_FINE_LOCATION)
                )
            }
            pendingLocationPermission?.success(LiveLocationPermission.toMap(state, fine, coarse))
            pendingLocationPermission = null
            // Diminta dari overlay: kembali ke aplikasi sebelumnya, kecuali diblokir (buka pengaturan aplikasi).
            if (locationRequestFromOverlay) {
                locationRequestFromOverlay = false
                if (state == LiveLocationPermission.State.BLOCKED) {
                    try {
                        startActivity(
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                        )
                    } catch (_: Exception) {
                    }
                } else {
                    moveTaskToBack(true)
                }
            }
        }
    }

    private fun hasPermission(p: String) = checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED

    /** Dialog izin lokasi. Presisi dan perkiraan diminta bersamaan, sesuai aturan Android 12+. */
    private fun requestLocationPermission(result: MethodChannel.Result?) {
        val fine = hasPermission(Manifest.permission.ACCESS_FINE_LOCATION)
        val coarse = hasPermission(Manifest.permission.ACCESS_COARSE_LOCATION)
        if (fine) {
            result?.success(LiveLocationPermission.toMap(LiveLocationPermission.State.GRANTED, true, coarse))
            if (locationRequestFromOverlay) {
                locationRequestFromOverlay = false
                moveTaskToBack(true)
            }
            return
        }
        if (pendingLocationPermission != null) {
            result?.error("LOCATION_BUSY", "Permintaan izin lokasi masih berjalan.", null)
            return
        }
        pendingLocationPermission = result
        requestPermissions(
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION),
            LiveLocationPermission.REQUEST_CODE,
        )
    }

    /** Catat permintaan dari overlay; dialog baru ditampilkan di onResume, saat aktivitas sudah terlihat. */
    private fun noteLocationIntent(i: Intent?) {
        if (i?.getBooleanExtra(LiveLocationPermission.EXTRA_REQUEST, false) == true) {
            i.removeExtra(LiveLocationPermission.EXTRA_REQUEST)
            locationIntentPending = true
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

    override fun onPause() {
        NativeEvents.appInForeground = false
        OverlayService.onForegroundChanged()
        super.onPause()
    }

    override fun onDestroy() {
        if (NativeEvents.channel === channel) NativeEvents.channel = null
        super.onDestroy()
    }

    override fun onResume() {
        super.onResume()
        NativeEvents.appInForeground = true
        // Tombol AI melayang disembunyikan selama WRT di depan.
        OverlayService.onForegroundChanged()
        // Saat WRT di depan, panel yang diminta pengguna langsung dihidupkan lagi.
        OverlayService.ensureRunning(this)
        if (locationIntentPending) {
            locationIntentPending = false
            locationRequestFromOverlay = true
            requestLocationPermission(null)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        noteLocationIntent(intent)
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
