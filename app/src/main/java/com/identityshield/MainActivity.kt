package com.frostbyte.identityshield

import android.content.Intent
import android.content.Context
import android.Manifest
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.ImageView
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import com.frostbyte.identityshield.audit.IpChecker
import com.frostbyte.identityshield.audit.DnsLeakChecker
import com.frostbyte.identityshield.audit.Ipv6Checker
import com.frostbyte.identityshield.audit.ProxyAudit
import com.frostbyte.identityshield.audit.ProxyEndpoint
import com.frostbyte.identityshield.audit.WebRtcAudit
import com.frostbyte.identityshield.browser.PrivateBrowser
import com.frostbyte.identityshield.core.WebUrlPolicy
import com.frostbyte.identityshield.location.CustomCoordinates
import com.frostbyte.identityshield.location.SystemLocationState
import com.frostbyte.identityshield.location.SystemMockLocationService
import com.frostbyte.identityshield.overlay.OverlayService
import com.frostbyte.identityshield.profiles.Profile
import com.frostbyte.identityshield.profiles.ProfileManager
import kotlinx.coroutines.delay

class MainActivity : ComponentActivity() {
    private var overlayPermissionGranted by mutableStateOf(false)
    private var overlayPermissionRequested = false
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        overlayPermissionGranted = Settings.canDrawOverlays(this)
        setContent {
            IdentityShieldScreen(overlayPermissionGranted) {
                overlayPermissionRequested = true
                startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                    Uri.parse("package:$packageName")))
            }
        }
    }

    override fun onResume() {
        super.onResume()
        overlayPermissionGranted = Settings.canDrawOverlays(this)
        if (overlayPermissionRequested) {
            overlayPermissionRequested = false
            if (overlayPermissionGranted) startService(Intent(this, OverlayService::class.java))
        }
    }
}

@Composable
private fun IdentityShieldScreen(overlayPermissionGranted: Boolean, requestOverlayPermission: () -> Unit) {
    val ctx = LocalContext.current
    val clipboard = LocalClipboardManager.current
    val appearance = remember { ctx.getSharedPreferences("wrt_appearance", Context.MODE_PRIVATE) }
    var darkTheme by remember { mutableStateOf(appearance.getBoolean("dark_theme", false)) }
    val manager = remember { ProfileManager(ctx) }
    var p by remember { mutableStateOf(manager.active()) }
    var url by remember { mutableStateOf("") }
    var ip by remember { mutableStateOf("-") }
    var proxyIp by remember { mutableStateOf("Belum diuji") }
    var dnsStatus by remember { mutableStateOf("Belum diuji") }
    var ipv6Status by remember { mutableStateOf("Belum diuji") }
    var overlayOn by remember { mutableStateOf(false) }
    LaunchedEffect(overlayPermissionGranted) { overlayOn = overlayPermissionGranted }
    var launchError by remember { mutableStateOf("") }
    var suggestionMessage by remember { mutableStateOf("") }
    var showAdvancedSettings by remember { mutableStateOf(false) }
    var showResetConfirmation by remember { mutableStateOf(false) }
    val systemLocationPrefs = remember { ctx.getSharedPreferences(SystemLocationState.PREFS, Context.MODE_PRIVATE) }
    var systemLatitude by remember { mutableStateOf(systemLocationPrefs.getString(SystemLocationState.KEY_LATITUDE, "-6.2088") ?: "-6.2088") }
    var systemLongitude by remember { mutableStateOf(systemLocationPrefs.getString(SystemLocationState.KEY_LONGITUDE, "106.8456") ?: "106.8456") }
    var systemLocationActive by remember { mutableStateOf(SystemLocationState.isActive(ctx)) }
    var systemLocationStatus by remember { mutableStateOf(systemLocationPrefs.getString(SystemLocationState.KEY_STATUS, "Lokasi kustom belum aktif.") ?: "Lokasi kustom belum aktif.") }
    var webLocationPermissionGranted by remember {
        mutableStateOf(
            ContextCompat.checkSelfPermission(ctx, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
                ContextCompat.checkSelfPermission(ctx, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        )
    }
    var pendingCoordinates by remember { mutableStateOf<CustomCoordinates?>(null) }
    var locationSettingsMessage by remember { mutableStateOf("") }
    var appQuery by remember { mutableStateOf("") }
    var appLaunchMessage by remember { mutableStateOf("") }
    var installedApps by remember { mutableStateOf(loadLaunchableApps(ctx)) }

    fun update(n: Profile) { p = n; manager.save(n) }

    fun startSystemLocation(coordinates: CustomCoordinates) {
        systemLocationPrefs.edit()
            .putString(SystemLocationState.KEY_LATITUDE, coordinates.latitude.toString())
            .putString(SystemLocationState.KEY_LONGITUDE, coordinates.longitude.toString())
            .putString(SystemLocationState.KEY_STATUS, "Menyalakan provider lokasi Android…")
            .apply()
        val serviceIntent = Intent(ctx, SystemMockLocationService::class.java)
            .setAction(SystemMockLocationService.ACTION_START)
            .putExtra(SystemMockLocationService.EXTRA_LATITUDE, coordinates.latitude)
            .putExtra(SystemMockLocationService.EXTRA_LONGITUDE, coordinates.longitude)
        try {
            ContextCompat.startForegroundService(ctx, serviceIntent)
            locationSettingsMessage = "Permintaan dikirim. Jika gagal, pastikan WRT dipilih di Opsi developer sebagai aplikasi lokasi mock."
        } catch (error: Exception) {
            locationSettingsMessage = "Tidak dapat memulai layanan lokasi: ${error.message ?: error.javaClass.simpleName}"
        }
    }

    var notificationStartPermissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        val coordinates = pendingCoordinates
        pendingCoordinates = null
        if (granted && coordinates != null) startSystemLocation(coordinates)
        else locationSettingsMessage = "Izin notifikasi diperlukan agar status lokasi kustom selalu terlihat."
    }
    fun requestSystemLocation(coordinates: CustomCoordinates) {
        pendingCoordinates = coordinates
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(ctx, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            notificationStartPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            pendingCoordinates = null
            startSystemLocation(coordinates)
        }
    }

    val webLocationPermissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        webLocationPermissionGranted = granted || ContextCompat.checkSelfPermission(
            ctx, Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        locationSettingsMessage = if (webLocationPermissionGranted) {
            "WRT diizinkan membaca lokasi Android hanya ketika provider kustom aktif."
        } else {
            "Izin lokasi WRT tidak diberikan; situs di WebView tetap tidak dapat membaca lokasi."
        }
    }

    LaunchedEffect(systemLocationPrefs) {
        while (true) {
            val providerActive = SystemLocationState.isActive(ctx)
            val storedActive = systemLocationPrefs.getBoolean(SystemLocationState.KEY_ACTIVE, false)
            systemLocationActive = providerActive
            systemLocationStatus = if (!providerActive && storedActive) {
                "Status provider tidak terverifikasi; service mungkin berhenti. Aktifkan kembali untuk memulihkan lokasi kustom."
            } else {
                systemLocationPrefs.getString(SystemLocationState.KEY_STATUS, "Lokasi kustom belum aktif.") ?: "Lokasi kustom belum aktif."
            }
            delay(1000)
        }
    }

    val appColors = if (darkTheme) darkWrtColors() else lightWrtColors()
    MaterialTheme(colorScheme = appColors) {
        Scaffold(containerColor = Color.Transparent) { padding ->
            Column(
                Modifier.fillMaxSize()
                    .background(Brush.verticalGradient(listOf(appColors.background, appColors.surfaceVariant)))
                    .padding(padding).padding(20.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                    Column {
                        Text("WRT DROID", style = MaterialTheme.typography.headlineMedium)
                        Text("Wireless RootHide Tool · Privasi WebView", style = MaterialTheme.typography.bodyMedium)
                    }
                    TextButton(onClick = {
                        darkTheme = !darkTheme
                        appearance.edit().putBoolean("dark_theme", darkTheme).apply()
                    }) { Text(if (darkTheme) "Mode putih" else "Mode gelap") }
                }
                GlassPanel {
                    Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Pilih produk WRT", style = MaterialTheme.typography.titleMedium)
                        Text("WRT Web", style = MaterialTheme.typography.titleSmall)
                        Text("Cakupan: produk browser/web terpisah. Status: belum tersedia di source/arsip ini; tidak ada URL deployment untuk dibuka.", style = MaterialTheme.typography.bodySmall)
                        OutlinedButton(onClick = {}, enabled = false) { Text("WRT Web belum tersedia") }
                        HorizontalDivider()
                        Text("WRT Droid", style = MaterialTheme.typography.titleSmall)
                        Text("Cakupan: halaman yang dibuka dalam WebView aplikasi ini saja. Status: aplikasi Android ada; VPN seluruh perangkat tidak tersedia dan launcher tidak mengisolasi APK lain.", style = MaterialTheme.typography.bodySmall)
                    }
                }
                GlassPanel {
                    Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Ringkasan privasi", style = MaterialTheme.typography.titleMedium)
                        Text("Status konfigurasi — bukan sertifikasi keamanan atau tes kebocoran jaringan.", style = MaterialTheme.typography.bodySmall)
                        StatusLine("WebRTC", if (p.blockWebRtc) "Dibatasi sesuai konfigurasi" else "Tidak dibatasi")
                        StatusLine("JavaScript", if (p.javaScriptEnabled) "Aktif; situs lebih kompatibel" else "Nonaktif; sebagian situs dapat rusak")
                        StatusLine("Proxy WebView", when {
                            p.proxy.isBlank() -> "Tidak dikonfigurasi"
                            !isValidProxyEndpoint(p.proxy) -> "Format endpoint tidak valid"
                            else -> "Dikonfigurasi; koneksi belum tentu berhasil"
                        })
                        StatusLine("VPN seluruh perangkat", "Tidak aktif / belum tersedia")
                        StatusLine("Cakupan perlindungan", "WebView di dalam WRT saja")
                    }
                }
                GlassPanel {
                    Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Lokasi kustom sistem Android", style = MaterialTheme.typography.titleMedium)
                        StatusLine("Provider Android", if (systemLocationActive) "AKTIF · MOCK" else "TIDAK AKTIF")
                        Text(systemLocationStatus, style = MaterialTheme.typography.bodySmall)
                        Text("Masukkan koordinat yang ingin dipublikasikan oleh provider lokasi Android. Aplikasi lain yang membaca layanan lokasi Android mungkin menerima koordinat ini selama provider aktif; setiap aplikasi tetap memerlukan izin lokasinya sendiri dan dapat menolak lokasi mock atau menggunakan sumber lain.", style = MaterialTheme.typography.bodySmall)
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedTextField(
                                value = systemLatitude,
                                onValueChange = { systemLatitude = it },
                                label = { Text("Latitude") },
                                singleLine = true,
                                modifier = Modifier.weight(1f)
                            )
                            OutlinedTextField(
                                value = systemLongitude,
                                onValueChange = { systemLongitude = it },
                                label = { Text("Longitude") },
                                singleLine = true,
                                modifier = Modifier.weight(1f)
                            )
                        }
                        val coordinates = CustomCoordinates.parse(systemLatitude, systemLongitude)
                        OutlinedButton(onClick = {
                            val valid = coordinates
                            if (valid == null) {
                                locationSettingsMessage = "Koordinat tidak valid. Latitude: −90 sampai 90; longitude: −180 sampai 180."
                            } else {
                                systemLocationPrefs.edit()
                                    .putString(SystemLocationState.KEY_LATITUDE, valid.latitude.toString())
                                    .putString(SystemLocationState.KEY_LONGITUDE, valid.longitude.toString())
                                    .putString(SystemLocationState.KEY_STATUS, if (systemLocationActive) "Memperbarui provider lokasi Android…" else "Koordinat tersimpan; provider belum aktif.")
                                    .apply()
                                locationSettingsMessage = "Koordinat tersimpan."
                                if (systemLocationActive) requestSystemLocation(valid)
                            }
                        }, enabled = coordinates != null) { Text("Simpan koordinat") }
                        OutlinedButton(onClick = {
                            try {
                                ctx.startActivity(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS))
                            } catch (_: Exception) {
                                locationSettingsMessage = "Opsi developer tidak tersedia di perangkat ini."
                            }
                        }, modifier = Modifier.fillMaxWidth()) { Text("Buka Opsi developer") }
                        Text("Di Opsi developer, pilih **Pilih aplikasi lokasi mock → WRT Droid**. Android mensyaratkan persetujuan itu sebelum mengizinkan WRT mengirim lokasi sistem kustom.", style = MaterialTheme.typography.bodySmall)
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Button(
                                onClick = {
                                    val valid = coordinates
                                    if (valid == null) locationSettingsMessage = "Masukkan koordinat valid terlebih dahulu."
                                    else requestSystemLocation(valid)
                                },
                                enabled = !systemLocationActive && coordinates != null
                            ) { Text("Aktifkan lokasi sistem") }
                            OutlinedButton(
                                onClick = {
                                    ctx.stopService(Intent(ctx, SystemMockLocationService::class.java))
                                    systemLocationStatus = "Menghentikan provider lokasi Android…"
                                },
                                enabled = systemLocationActive
                            ) { Text("Hentikan") }
                        }
                        Text("Android menandai posisi yang dikirim provider uji sebagai lokasi mock. Ini bukan perubahan posisi fisik GPS; aplikasi dapat mendeteksi atau mengabaikannya, dan hasil tidak dijamin untuk setiap APK, WebView, layanan Google, lokasi berbasis jaringan, maupun lokasi IP.", style = MaterialTheme.typography.bodySmall)
                        Text(if (webLocationPermissionGranted) "Izin lokasi WRT WebView: diberikan. WebView hanya membuka akses ketika provider kustom aktif." else "Izin lokasi WRT WebView: belum diberikan. APK lain dapat memakai provider jika izinnya sendiri aktif; browser WRT tetap menolak akses situs.", style = MaterialTheme.typography.bodySmall)
                        if (!webLocationPermissionGranted) {
                            OutlinedButton(onClick = {
                                webLocationPermissionLauncher.launch(Manifest.permission.ACCESS_FINE_LOCATION)
                            }, modifier = Modifier.fillMaxWidth()) { Text("Izinkan lokasi sistem untuk browser WRT") }
                        }
                        if (locationSettingsMessage.isNotBlank()) Text(locationSettingsMessage, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
                    }
                }
                GlassPanel {
                    Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Mulai cepat · WRT Droid", style = MaterialTheme.typography.titleMedium)
                        Text("1. Tinjau status dan gunakan saran dasar terlebih dahulu.\n2. Proxy opsional: masukkan endpoint milikmu di Pengaturan Lanjutan.\n3. Masukkan alamat HTTPS pada bagian Tujuan lalu ketuk Jalankan.\n4. Periksa diagnostik hanya bila perlu, lalu tutup browser untuk mengakhiri sesi.", style = MaterialTheme.typography.bodySmall)
                        Text("Perlindungan berlaku untuk halaman yang dibuka di WebView WRT, bukan APK lain atau seluruh trafik perangkat.", style = MaterialTheme.typography.bodySmall)
                        OutlinedButton(onClick = { showAdvancedSettings = true }) { Text("Pengaturan proxy dan profil") }
                    }
                }
                GlassPanel {
                    Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Beranda Android", style = MaterialTheme.typography.titleMedium)
                        Text("Identity Shield dapat dipilih sebagai aplikasi Home. Aplikasi yang dibuka tetap berjalan normal; perlindungan WebView hanya berlaku di Identity Shield.", style = MaterialTheme.typography.bodySmall)
                        OutlinedButton(onClick = {
                            try { ctx.startActivity(Intent("android.settings.HOME_SETTINGS")) }
                            catch (_: Exception) { appLaunchMessage = "Pengaturan Home tidak tersedia pada perangkat ini." }
                        }) { Text("Pilih launcher default") }
                    }
                }

                GlassPanel {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Tujuan", style = MaterialTheme.typography.titleMedium)
                        OutlinedTextField(url, { url = it }, label = { Text("Paste URL tujuan") },
                            singleLine = true, modifier = Modifier.fillMaxWidth())
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedButton({ clipboard.getText()?.text?.let { url = it.trim() } }) { Text("Paste") }
                            Button({
                                launchError = ""
                                if (p.proxy.isNotBlank() && !isValidProxyEndpoint(p.proxy)) {
                                    launchError = "Format proxy harus host:port atau [IPv6]:port."
                                } else {
                                    val raw = url.trim()
                                    val target = if (raw.startsWith("http://", true) || raw.startsWith("https://", true)) raw else "https://$raw"
                                    val safeTarget = WebUrlPolicy.normalize(target)
                                    if (safeTarget == null) {
                                        launchError = "Masukkan domain atau URL http(s) yang valid tanpa username/password di URL."
                                    } else {
                                        ctx.startActivity(Intent(ctx, PrivateBrowser::class.java).putExtra("url", safeTarget))
                                    }
                                }
                            }, enabled = url.isNotBlank()) { Text("Jalankan") }
                        }
                        if (launchError.isNotBlank()) Text(launchError, color = MaterialTheme.colorScheme.error)
                    }
                }

                GlassPanel {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Saran sebelum mengisi", style = MaterialTheme.typography.titleMedium)
                        Text("• Pakai alias profil, bukan nama asli atau nama perangkat.\n• User-Agent boleh dikosongkan agar memakai nilai bawaan WebView Android.\n• Isi proxy hanya dengan endpoint dari penyedia milikmu; formatnya host:port, tanpa http:// dan tanpa password.\n• IP publik tidak diisi manual—cek hasil jaringan atau gunakan proxy tepercaya. Semua pengaturan profil di bawah hanya memengaruhi WebView WRT.", style = MaterialTheme.typography.bodySmall)
                        OutlinedButton(onClick = {
                            suggestionMessage = ""
                            update(p.copy(
                                name = "WRT Dasar",
                                userAgent = "",
                                language = "id-ID",
                                timezone = "Asia/Jakarta",
                                blockWebRtc = true,
                                javaScriptEnabled = true
                            ))
                            suggestionMessage = "Saran dasar diterapkan. Endpoint proxy yang sudah diisi tidak diubah."
                        }) { Text("Terapkan saran profil dasar") }
                        if (suggestionMessage.isNotBlank()) Text(suggestionMessage, style = MaterialTheme.typography.bodySmall)
                    }
                }

                GlassPanel {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Pengaturan dasar", style = MaterialTheme.typography.titleMedium)
                        Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                            Switch(p.blockWebRtc, { update(p.copy(blockWebRtc = it)) })
                            Spacer(Modifier.width(8.dp)); Text("Batasi WebRTC (status konfigurasi; bukan tes kebocoran)")
                        }
                        Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                            Switch(p.javaScriptEnabled, { update(p.copy(javaScriptEnabled = it)) })
                            Spacer(Modifier.width(8.dp)); Text("JavaScript aktif (kompatibilitas lebih baik; dapat menambah pelacakan)")
                        }
                        OutlinedButton(onClick = { showAdvancedSettings = !showAdvancedSettings }) {
                            Text(if (showAdvancedSettings) "Sembunyikan pengaturan lanjutan" else "Buka pengaturan lanjutan")
                        }
                        OutlinedButton(onClick = { showResetConfirmation = true }) { Text("Pulihkan profil default") }
                    }
                }

                if (showAdvancedSettings) GlassPanel {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Pengaturan lanjutan", style = MaterialTheme.typography.titleMedium)
                        Button({ p = manager.randomizeAndSave() }) { Text("Acak semua") }
                        Field("Nama profil / alias WRT (lokal)", p.name) { update(p.copy(name = it)) }
                        Field("User-Agent", p.userAgent) { update(p.copy(userAgent = it)) }
                        Text("Biarkan kosong untuk User-Agent bawaan Android System WebView; isi manual hanya jika memahami dampaknya.", style = MaterialTheme.typography.bodySmall)
                        Field("Bahasa", p.language) { update(p.copy(language = it)) }
                        Field("Zona waktu", p.timezone) { update(p.copy(timezone = it)) }
                        Field("Platform", p.platform) { update(p.copy(platform = it)) }
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Field("Lebar", p.screenWidth.toString(), Modifier.weight(1f)) { it.toIntOrNull()?.let { v -> update(p.copy(screenWidth = v)) } }
                            Field("Tinggi", p.screenHeight.toString(), Modifier.weight(1f)) { it.toIntOrNull()?.let { v -> update(p.copy(screenHeight = v)) } }
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Field("Core CPU", p.cores.toString(), Modifier.weight(1f)) { it.toIntOrNull()?.let { v -> update(p.copy(cores = v)) } }
                            Field("RAM (GB)", p.memoryGb.toString(), Modifier.weight(1f)) { it.toIntOrNull()?.let { v -> update(p.copy(memoryGb = v)) } }
                        }
                        Field("Proxy milikmu (host:port, opsional)", p.proxy) { update(p.copy(proxy = it.trim())) }
                        Text("Contoh format saja: proxy.example.net:8080 atau [2001:db8::1]:8080. Itu bukan server aktif; gunakan host/port dari layanan proxy milikmu. Kolom ini tidak menerima username/password.", style = MaterialTheme.typography.bodySmall)
                        Text(
                            "Alias, User-Agent, platform, bahasa, zona waktu, dan metrik layar hanya mengatur WebView WRT—bukan nama perangkat atau identitas APK Android lain. IP publik tidak dapat dipilih sembarang dari aplikasi: jaringan/proxy/VPN yang menentukan IP keluar. Proxy/domain di atas hanya untuk WebView; VPN sistem belum aktif.",
                            style = MaterialTheme.typography.bodySmall
                        )
                        OutlinedButton(onClick = {
                            try { ctx.startActivity(Intent("android.settings.PRIVATE_DNS_SETTINGS")) }
                            catch (_: Exception) { launchError = "Pengaturan Private DNS tidak tersedia pada versi Android ini." }
                        }) { Text("Atur Private DNS Android") }
                        OutlinedButton(onClick = {
                            try { ctx.startActivity(Intent("android.settings.DEVICE_INFO_SETTINGS")) }
                            catch (_: Exception) { launchError = "Pengaturan info perangkat tidak tersedia pada perangkat ini." }
                        }) { Text("Buka info/nama perangkat Android") }
                        Text(
                            "Nama perangkat dan Private DNS hanya bisa diubah lewat Pengaturan Android jika produsen menyediakan kontrolnya. Kolom domain proxy bukan DNS publik kustom dan tidak mengubah DNS sistem.",
                            style = MaterialTheme.typography.bodySmall
                        )
                        Text("Aktif berarti WebRTC diblokir. Jika WebView tak mendukung perlindungan awal, JavaScript dimatikan sebagai alternatif.", style = MaterialTheme.typography.bodySmall)
                        Text("Izin kamera, mikrofon, dan tangkapan layar tetap ditolak. Geolokasi situs hanya bisa diberikan dengan provider lokasi mock aktif, izin lokasi Android untuk WRT, origin HTTPS, dan persetujuan pengguna. Jika WebRTC tidak diblokir, situs dapat memakai WebRTC.", style = MaterialTheme.typography.bodySmall)
                    }
                }

                GlassPanel {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Ikon melayang", style = MaterialTheme.typography.titleMedium)
                        Text("Ketuk ikon = acak identitas & muat ulang. Tekan lama = tutup.", style = MaterialTheme.typography.bodySmall)
                        Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                            Switch(overlayOn, { on ->
                                if (on && !overlayPermissionGranted) {
                                    requestOverlayPermission()
                                } else {
                                    overlayOn = on
                                    val i = Intent(ctx, OverlayService::class.java)
                                    if (on) ctx.startService(i) else ctx.stopService(i)
                                }
                            })
                            Spacer(Modifier.width(8.dp)); Text(if (overlayPermissionGranted) "Tampilkan ikon di atas aplikasi" else "Izin tampil di atas aplikasi belum diberikan")
                        }
                    }
                }

                GlassPanel {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Aplikasi di beranda", style = MaterialTheme.typography.titleMedium)
                        Text("Pilih Buka untuk menjalankan aplikasi secara normal. Jika izin overlay dan ikon melayang aktif, ikon Identity Shield dapat tetap terlihat di atas aplikasi tersebut. Pengaturan identitas/WebRTC/proxy di sini tidak diterapkan ke APK lain.", style = MaterialTheme.typography.bodySmall)
                        Text("Untuk membuka tautan web dari aplikasi lain dengan pengaturan Identity Shield, gunakan menu Bagikan atau Buka dengan Android lalu pilih Identity Shield. Yang dibuka di sini adalah halaman web di WebView Identity Shield; APK sumber tetap tidak diubah.", style = MaterialTheme.typography.bodySmall)
                        OutlinedTextField(
                            value = appQuery,
                            onValueChange = { appQuery = it },
                            label = { Text("Cari aplikasi") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth()
                        )
                        OutlinedButton(onClick = { installedApps = loadLaunchableApps(ctx) }) { Text("Muat ulang daftar") }
                        if (appLaunchMessage.isNotBlank()) Text(appLaunchMessage, style = MaterialTheme.typography.bodySmall)
                        val matches = installedApps.filter { it.label.contains(appQuery, ignoreCase = true) }
                        Text("${matches.size} aplikasi cocok dari ${installedApps.size} aplikasi yang dapat dibuka.", style = MaterialTheme.typography.bodySmall)
                        if (matches.isEmpty()) {
                            Text("Tidak ada aplikasi peluncur yang cocok.", style = MaterialTheme.typography.bodySmall)
                        } else {
                            matches.chunked(2).forEach { rowApps ->
                                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                    rowApps.forEach { app ->
                                        ElevatedCard(
                                            modifier = Modifier.weight(1f).heightIn(min = 108.dp),
                                            onClick = {
                                                appLaunchMessage = ""
                                                try {
                                                    val launchIntent = ctx.packageManager.getLaunchIntentForPackage(app.packageName)
                                                    if (launchIntent == null) appLaunchMessage = "Aplikasi tidak menyediakan aktivitas peluncur."
                                                    else ctx.startActivity(launchIntent)
                                                } catch (e: Exception) {
                                                    appLaunchMessage = "Tidak dapat membuka aplikasi: ${e.message ?: "kesalahan Android"}"
                                                }
                                            }
                                        ) {
                                            Column(Modifier.fillMaxSize().padding(10.dp), horizontalAlignment = androidx.compose.ui.Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                                AndroidView(
                                                    modifier = Modifier.size(48.dp),
                                                    factory = { viewContext -> ImageView(viewContext).apply {
                                                        scaleType = ImageView.ScaleType.FIT_CENTER
                                                        contentDescription = app.label
                                                        setImageDrawable(runCatching {
                                                            ctx.packageManager.getApplicationIcon(app.packageName)
                                                        }.getOrNull())
                                                    } }
                                                )
                                                Text(app.label, style = MaterialTheme.typography.bodySmall, maxLines = 2, textAlign = TextAlign.Center)
                                            }
                                        }
                                    }
                                    if (rowApps.size == 1) Spacer(Modifier.weight(1f))
                                }
                            }
                        }
                    }
                }

                GlassPanel {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Diagnostik koneksi", style = MaterialTheme.typography.titleMedium)
                        Text("Tes ini hanya memeriksa permintaan tertentu. Hasilnya bukan audit keamanan atau bukti seluruh trafik terlindungi.", style = MaterialTheme.typography.bodySmall)
                        Text(WebRtcAudit.configurationStatus(p.blockWebRtc, p.javaScriptEnabled), style = MaterialTheme.typography.bodySmall)
                        Text("Proxy WebView: ${if (p.proxy.isBlank()) "tidak dikonfigurasi" else p.proxy}. VPN sistem: tidak aktif (belum ada tunnel).", style = MaterialTheme.typography.bodySmall)
                        Text("IP langsung perangkat (bukan proxy): $ip", style = MaterialTheme.typography.bodySmall)
                        OutlinedButton({
                            ip = "memeriksa..."
                            IpChecker.fetch { result -> (ctx as? ComponentActivity)?.runOnUiThread { ip = result } }
                        }) { Text("Cek IP langsung") }
                        Text("IP keluar via proxy (tes endpoint terpisah): ${proxyIp.removePrefix("IP keluar via proxy: ")}", style = MaterialTheme.typography.bodySmall)
                        OutlinedButton({
                            if (p.proxy.isBlank()) proxyIp = "Masukkan endpoint proxy terlebih dahulu."
                            else {
                                proxyIp = "menguji koneksi HTTPS melalui proxy..."
                                ProxyAudit.fetchPublicIp(p.proxy) { result ->
                                    (ctx as? ComponentActivity)?.runOnUiThread { proxyIp = result }
                                }
                            }
                        }, enabled = proxyIp != "menguji koneksi HTTPS melalui proxy...") { Text("Uji IP proxy") }
                        Text("Tes proxy adalah permintaan terpisah via host:port; hasilnya bukan bukti bahwa seluruh request WebView memakai rute yang sama atau bebas kebocoran.", style = MaterialTheme.typography.bodySmall)
                        HorizontalDivider()
                        Text("DNS sistem: $dnsStatus", style = MaterialTheme.typography.bodySmall)
                        Text("Lookup DNS memakai resolver yang dikonfigurasi Android/jaringan; cache OS mungkin berlaku. Hasil sukses hanya membuktikan nama uji berhasil di-resolve, bukan mengidentifikasi resolver atau membuktikan bebas DNS leak.", style = MaterialTheme.typography.bodySmall)
                        OutlinedButton({
                            dnsStatus = "sedang menguji lookup example.com melalui resolver sistem..."
                            DnsLeakChecker.check { result -> (ctx as? ComponentActivity)?.runOnUiThread { dnsStatus = result } }
                        }, enabled = !dnsStatus.startsWith("sedang menguji")) { Text("Uji lookup DNS sistem") }
                        Text("IPv6 keluar: $ipv6Status", style = MaterialTheme.typography.bodySmall)
                        Text("Tes ini mengirim request HTTPS ke api6.ipify.org; layanan tersebut menerima alamat IP publik. Hasil hanya berlaku untuk koneksi aplikasi ini ke endpoint IPv6, bukan audit kebocoran semua trafik atau proxy.", style = MaterialTheme.typography.bodySmall)
                        OutlinedButton({
                            ipv6Status = "sedang menguji koneksi HTTPS IPv6..."
                            Ipv6Checker.check { result -> (ctx as? ComponentActivity)?.runOnUiThread { ipv6Status = result } }
                        }, enabled = !ipv6Status.startsWith("sedang menguji")) { Text("Uji koneksi IPv6") }
                    }
                }

                GlassPanel {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text("Yang masih bisa terdeteksi", style = MaterialTheme.typography.titleMedium)
                        Text(
                            "Empat sinyal berikut tetap dapat terlihat meskipun sebagian identitas browser disamarkan:",
                            style = MaterialTheme.typography.bodySmall
                        )
                        Text("1. WebRTC leak: WebRTC berpotensi mencoba koneksi langsung dan mengekspos alamat jaringan. Aktifkan tombol pemblokiran WebRTC; jika injeksi awal tidak didukung, aplikasi mematikan JavaScript halaman. Uji pada WebView/perangkat sasaran; proxy WebView bukan VPN sistem.", style = MaterialTheme.typography.bodySmall)
                        Text("2. TLS / JA3 fingerprint: pola TLS handshake dapat mengungkap keluarga stack Android/WebView. Penggantian User-Agent tidak mengubah TLS fingerprint; proxy biasa juga umumnya hanya mengubah rute/IP.", style = MaterialTheme.typography.bodySmall)
                        Text("3. Behavioral fingerprint: ritme mengetik, jeda klik, kecepatan scroll, dan gerakan dapat dikorelasikan. Pengacakan profil browser tidak menyamarkan pola perilaku ini.", style = MaterialTheme.typography.bodySmall)
                        Text("4. Reputasi IP proxy: situs bisa mengenali alamat proxy gratis, datacenter, atau IP bersama dan membatasi aksesnya. Proxy mengubah alamat yang terlihat jika berhasil, tetapi tidak menjamin koneksi dianggap sebagai IP residensial atau tidak diblokir.", style = MaterialTheme.typography.bodySmall)
                        Text("Catatan: pesan yang diberikan berisi empat poin, bukan lima. Tidak ada metode di aplikasi ini yang menjamin anonimitas atau mengalahkan seluruh pelacakan.", style = MaterialTheme.typography.bodySmall)
                    }
                }

                Text(
                    "Catatan: perubahan hanya berlaku untuk browser di dalam aplikasi ini. " +
                        "Aplikasi biasa tidak bisa mengubah Android ID/IMEI/hardware perangkat atau IP sistem. " +
                        "IP yang terlihat hanya berubah bila proxy yang dipakai berhasil merutekan koneksi. Aplikasi ini belum menyediakan VPN sistem. Gunakan untuk privasi dan pengujian " +
                        "situs milikmu sendiri, patuhi aturan situs tujuan.",
                    style = MaterialTheme.typography.bodySmall
                )
            }
        }
    }
    if (showResetConfirmation) {
        AlertDialog(
            onDismissRequest = { showResetConfirmation = false },
            title = { Text("Pulihkan profil default?") },
            text = { Text("Pengaturan profil browser dan endpoint proxy tersimpan akan diganti dengan nilai default. Ini tidak mengubah pengaturan Android atau aplikasi lain.") },
            confirmButton = {
                TextButton(onClick = {
                    val defaults = Profile().sanitized()
                    update(defaults)
                    showResetConfirmation = false
                    suggestionMessage = "Profil default dipulihkan; proxy dikosongkan."
                }) { Text("Pulihkan") }
            },
            dismissButton = { TextButton(onClick = { showResetConfirmation = false }) { Text("Batal") } }
        )
    }
}

@Composable
private fun StatusLine(label: String, status: String) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(label, style = MaterialTheme.typography.bodyMedium)
        Spacer(Modifier.width(12.dp))
        Text(status, style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.End, modifier = Modifier.weight(1f))
    }
}

private fun lightWrtColors() = lightColorScheme(
    primary = Color(0xFF176B72),
    onPrimary = Color.White,
    secondary = Color(0xFF4A647A),
    background = Color(0xFFF3F8FC),
    surface = Color(0xFFFFFFFF),
    surfaceVariant = Color(0xFFDCECF1),
    onSurface = Color(0xFF17252D),
    onSurfaceVariant = Color(0xFF42545E),
    outline = Color(0xFF78949E)
)

private fun darkWrtColors() = darkColorScheme(
    primary = Color(0xFF9BE3E8),
    onPrimary = Color(0xFF00363A),
    secondary = Color(0xFFC3D8F1),
    background = Color(0xFF0B1118),
    surface = Color(0xFF17232D),
    surfaceVariant = Color(0xFF253541),
    onSurface = Color(0xFFF2F6F8),
    onSurfaceVariant = Color(0xFFC0CFD7),
    outline = Color(0xFF78919D)
)

@Composable
private fun GlassPanel(content: @Composable ColumnScope.() -> Unit) {
    Card(
        shape = RoundedCornerShape(22.dp),
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surface.copy(alpha = 0.84f)
        ),
        elevation = CardDefaults.cardElevation(defaultElevation = 3.dp),
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline.copy(alpha = 0.42f)),
        content = content
    )
}

@Composable
private fun Field(label: String, value: String, modifier: Modifier = Modifier.fillMaxWidth(), onChange: (String) -> Unit) {
    OutlinedTextField(value, onChange, label = { Text(label) }, modifier = modifier)
}

private data class LaunchableApp(val label: String, val packageName: String)

private fun loadLaunchableApps(context: Context): List<LaunchableApp> {
    val query = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
    return context.packageManager.queryIntentActivities(query, 0)
        .mapNotNull { resolve ->
            val packageName = resolve.activityInfo?.packageName ?: return@mapNotNull null
            if (packageName == context.packageName) return@mapNotNull null
            val label = resolve.loadLabel(context.packageManager)?.toString()?.trim().orEmpty()
            if (label.isBlank()) null else LaunchableApp(label, packageName)
        }
        .distinctBy { it.packageName }
        .sortedBy { it.label.lowercase() }
}

private fun isValidProxyEndpoint(value: String): Boolean {
    return ProxyEndpoint.parse(value) != null
}
