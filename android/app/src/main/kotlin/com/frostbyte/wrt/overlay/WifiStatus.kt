package com.frostbyte.wrt.overlay

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.wifi.ScanResult
import android.net.wifi.WifiManager
import android.os.Build
import android.os.SystemClock
import java.net.Inet4Address
import kotlin.math.abs

/*
 * Bagian WiFi di kolom W-Enggine, LAPIS 1: semua data berasal dari HP sendiri, tanpa sandi router.
 *
 * Android sudah tahu ini begitu WiFi terhubung: nama (SSID), pita, kanal, lebar kanal, standar (n/ac/ax),
 * keamanan, kecepatan tautan, kekuatan sinyal (dBm), IP, gateway, dan DNS. Syaratnya izin Lokasi diberikan dan
 * Lokasi HP dinyalakan; tanpa itu Android menyembunyikan nama WiFi (dan daftar WiFi sekitar).
 *
 * Bagian murni (format, saran kanal) dipisah dari pembaca perangkat supaya bisa diuji tanpa HP.
 * Hanya BACA: tidak ada yang diubah di router maupun di WiFi HP.
 */

/** Satu WiFi lain di sekitar (dari hasil pindai terakhir Android) untuk menilai keramaian kanal. */
internal data class Neighbor(val channel: Int, val mhz: Int, val bssid: String)

/** Mengapa Android menyembunyikan nama WiFi. Menentukan tombol perbaikan di kolom ([WifiFix]). */
internal enum class WifiHidden { PERMISSION, LOCATION_OFF, OTHER }

/** Potret WiFi yang sedang tersambung. [onWifi] false = bidang lain tidak berarti. */
internal data class WifiDetail(
    val onWifi: Boolean,
    /** Null = Android menyembunyikan nama; alasannya ada di [hiddenReason]. */
    val ssid: String? = null,
    val hiddenReason: String? = null,
    val bssid: String? = null,
    val band: String? = null,
    val freqMhz: Int? = null,
    val channel: Int? = null,
    val width: String? = null,
    val standard: String? = null,
    val security: String? = null,
    val linkMbps: Int? = null,
    val rxMbps: Int? = null,
    val txMbps: Int? = null,
    val rssi: Int? = null,
    val ip: String? = null,
    val prefix: Int? = null,
    val gateway: String? = null,
    /** DNS milik jaringan WiFi ini (bukan DNS pilihan VPN WRT). Kosong = tidak terbaca. */
    val dns: List<String> = emptyList(),
    /** Terisi hanya bila [ssid] null; sumber dari [hiddenReason]. */
    val hiddenCause: WifiHidden? = null,
) {
    companion object {
        val NONE = WifiDetail(onWifi = false)
    }
}

/** Pembulatan dan penerjemahan nilai mentah Android. Murni. */
internal object WifiFmt {
    /** Frekuensi (MHz) -> nomor kanal. Null bila di luar pita 2,4 / 5 / 6 GHz. */
    fun channel(mhz: Int): Int? = when (mhz) {
        2484 -> 14
        5935 -> 2                                   // satu-satunya kanal 6 GHz di bawah 5955
        in 2412..2472 -> (mhz - 2407) / 5
        in 5160..5885 -> (mhz - 5000) / 5
        in 5955..7115 -> (mhz - 5950) / 5
        else -> null
    }

    /** Kode ScanResult.CHANNEL_WIDTH_* -> teks. */
    fun width(code: Int?): String? = when (code) {
        0 -> "20 MHz"
        1 -> "40 MHz"
        2 -> "80 MHz"
        3 -> "160 MHz"
        4 -> "80+80 MHz"
        5 -> "320 MHz"
        else -> null
    }

    /** Kode WifiInfo.getWifiStandard (Android 11+) -> teks. */
    fun standard(code: Int?): String? = when (code) {
        1 -> "Wi‑Fi lama (a/b/g)"
        4 -> "Wi‑Fi 4 (n)"
        5 -> "Wi‑Fi 5 (ac)"
        6 -> "Wi‑Fi 6 (ax)"
        7 -> "WiGig (ad)"
        8 -> "Wi‑Fi 7 (be)"
        else -> null
    }

    /** Teks "capabilities" milik ScanResult (mis. "[WPA2-PSK-CCMP][ESS]") -> nama keamanan. Null bila tak ada. */
    fun security(capabilities: String?): String? {
        val c = capabilities?.uppercase() ?: return null
        return when {
            "EAP" in c -> if ("SAE" in c || "WPA3" in c) "WPA3‑Enterprise" else "WPA2‑Enterprise"
            "SAE" in c -> if ("PSK" in c) "WPA2/WPA3" else "WPA3"
            "OWE" in c -> "OWE (terenkripsi)"
            "WPA-" in c && "WPA2" in c -> "WPA/WPA2"
            "WPA2" in c || "RSN" in c -> "WPA2"
            "WPA" in c -> "WPA"
            "WEP" in c -> "WEP"
            else -> "Terbuka"
        }
    }

    /**
     * Kode WifiInfo.getCurrentSecurityType (Android 12+) -> nama keamanan. Dipakai sebagai cadangan bila hasil
     * pindai Android belum memuat WiFi ini. Kode PSK tidak membedakan WPA dan WPA2, jadi ditulis "WPA/WPA2".
     */
    fun securityType(code: Int?): String? = when (code) {
        0 -> "Terbuka"
        1 -> "WEP"
        2 -> "WPA/WPA2"
        3 -> "WPA2‑Enterprise"
        4 -> "WPA3"
        5, 9 -> "WPA3‑Enterprise"
        6 -> "OWE (terenkripsi)"
        7, 8 -> "WAPI"
        10, 11 -> "Passpoint"
        12 -> "DPP"
        else -> null                                // -1 = tidak diketahui
    }

    /** Ambang sama dengan batang sinyal W-Enggine ([SignalSampler.levelFromDbm], Wi-Fi). */
    fun signalWord(dbm: Int): String = when (SignalSampler.levelFromDbm(dbm, cellular = false)) {
        4 -> "Sangat kuat"
        3 -> "Baik"
        2 -> "Sedang"
        else -> "Lemah"
    }

    fun tone(dbm: Int?): Tone = when (dbm?.let { SignalSampler.levelFromDbm(it, cellular = false) }) {
        null -> Tone.NORMAL
        1 -> Tone.BAD
        2 -> Tone.WARN
        else -> Tone.GOOD
    }

    /** Jumlah byte jadi teks pendek, format sama dengan kecepatan di kolom ("1.2 GB"). */
    fun size(bytes: Long): String = when {
        bytes < 1024L -> "$bytes B"
        bytes < 1024L * 1024L -> String.format(java.util.Locale.US, "%.0f KB", bytes / 1024.0)
        bytes < 1024L * 1024L * 1024L -> String.format(java.util.Locale.US, "%.1f MB", bytes / 1048576.0)
        else -> String.format(java.util.Locale.US, "%.2f GB", bytes / 1073741824.0)
    }
}

/** Teks tiap baris bagian WiFi dari [WifiDetail]. Murni. */
internal object WifiRows {
    private const val DASH = "—"

    fun name(d: WifiDetail): String = when {
        !d.onWifi -> "Tidak tersambung Wi‑Fi"
        d.ssid != null -> d.ssid + (d.security?.let { " · $it" } ?: "")
        else -> d.hiddenReason ?: DASH
    }

    fun band(d: WifiDetail): String =
        if (!d.onWifi) DASH else listOfNotNull(d.band, d.standard).joinToString(" · ").ifEmpty { DASH }

    fun channel(d: WifiDetail): String =
        if (!d.onWifi) DASH else listOfNotNull(d.channel?.toString(), d.width).joinToString(" · ").ifEmpty { DASH }

    fun link(d: WifiDetail): String {
        val base = d.linkMbps?.takeIf { d.onWifi && it > 0 } ?: return DASH
        val rx = d.rxMbps
        val tx = d.txMbps
        return if (rx != null && tx != null && rx > 0 && tx > 0) "$base Mbps (↓$rx ↑$tx)" else "$base Mbps"
    }

    /** "192.168.1.23/24"; tanpa panjang awalan bila tidak terbaca. */
    fun ip(d: WifiDetail): String {
        val ip = d.ip?.takeIf { d.onWifi } ?: return DASH
        return d.prefix?.takeIf { it in 1..32 }?.let { "$ip/$it" } ?: ip
    }

    fun gateway(d: WifiDetail): String = d.gateway?.takeIf { d.onWifi } ?: DASH

    /** Paling banyak tiga alamat, sisanya "+N" (sama dengan baris Server DNS di bagian Server). */
    fun dns(d: WifiDetail): String = if (!d.onWifi) DASH else Fmt.list(d.dns)

    fun signal(d: WifiDetail): String {
        val r = d.rssi?.takeIf { d.onWifi } ?: return DASH
        return "${WifiFmt.signalWord(r)} · $r dBm"
    }
}

/**
 * Tombol di bawah bagian WiFi saat nama disembunyikan karena Lokasi: satu ketukan membuka layar pengaturan yang
 * tepat. Android tidak membolehkan kolom melayang meminta izin langsung, jadi yang dibuka adalah halaman pengaturannya.
 */
internal enum class WifiFix(val label: String, val desc: String) {
    ALLOW_LOCATION("Izinkan Lokasi", "Buka pengaturan izin WRT untuk mengizinkan Lokasi, supaya nama WiFi terbaca"),
    TURN_ON_LOCATION("Nyalakan Lokasi", "Buka pengaturan Lokasi HP, supaya nama WiFi terbaca");

    companion object {
        /** Null = tidak ada yang perlu diperbaiki di sini (nama terbaca, tidak di WiFi, atau sebab lain). */
        fun of(d: WifiDetail?): WifiFix? {
            if (d == null || !d.onWifi || d.ssid != null) return null
            return when (d.hiddenCause) {
                WifiHidden.PERMISSION -> ALLOW_LOCATION
                WifiHidden.LOCATION_OFF -> TURN_ON_LOCATION
                else -> null
            }
        }

        fun reason(cause: WifiHidden): String = when (cause) {
            WifiHidden.PERMISSION -> "Nama disembunyikan (izinkan Lokasi untuk WRT)"
            WifiHidden.LOCATION_OFF -> "Nama disembunyikan (nyalakan Lokasi HP)"
            WifiHidden.OTHER -> "Nama disembunyikan oleh Android"
        }
    }
}

/**
 * Satu baris saran. Urutan: keamanan, sinyal WiFi lemah, sinyal 4G router lemah, kanal ramai. Kosong bila tidak ada yang perlu disarankan.
 * Saran kanal hanyalah perkiraan dari daftar WiFi sekitar yang terakhir dipindai Android.
 */
internal object WifiAdvice {
    const val WEAK_DBM = -80
    /** WiFi lain yang tumpang tindih dengan kanal kita, mulai dari sini kanal dianggap ramai. */
    const val CROWD_MIN = 3
    /** RSRP router 4G di bawah ini = lemah (sama dengan batas bawah "Sedang" di batang sinyal seluler). */
    const val LTE_WEAK_DBM = -105

    private val CH_24 = listOf(1, 6, 11)
    private val CH_5 = listOf(36, 40, 44, 48, 149, 153, 157, 161)

    private fun is24(mhz: Int) = mhz in 2400..2500

    /** Berapa WiFi lain yang berbagi atau menimpa kanal [ch]. 2,4 GHz: selisih kanal ≤ 4 saling menimpa. */
    fun load(ch: Int, band24: Boolean, others: List<Neighbor>): Int =
        others.count { if (band24) abs(it.channel - ch) <= 4 else it.channel == ch }

    fun channelTip(cur: Int, mhz: Int, others: List<Neighbor>): String? {
        if (mhz in 5925..7125) return null          // 6 GHz: terlalu lega, tidak disarankan apa pun
        val band24 = is24(mhz)
        val same = others.filter { is24(it.mhz) == band24 }
        val here = load(cur, band24, same)
        if (here < CROWD_MIN) return null
        val best = (if (band24) CH_24 else CH_5).filter { it != cur }
            .minByOrNull { load(it, band24, same) } ?: return null
        if (load(best, band24, same) > here - 2) return null      // pindah harus jelas lebih lega
        return "Kanal $cur ramai ($here WiFi lain), pindah ke $best"
    }

    /** Saran dari Lapis 2: sinyal 4G router lemah. Null bila router tidak memberi RSRP atau sinyalnya cukup. */
    fun lteTip(live: RouterLive?): String? {
        val r = live?.rsrp ?: return null
        return if (r <= LTE_WEAK_DBM) "Sinyal 4G router lemah ($r dBm). Pindahkan router dekat jendela atau tempat lebih tinggi." else null
    }

    fun pick(d: WifiDetail?, others: List<Neighbor>, live: RouterLive? = null): String? {
        if (d == null || !d.onWifi) return null
        when (d.security) {
            "Terbuka" -> return "WiFi ini tanpa sandi; lalu lintas bisa disadap. Pakai WPA2 atau WPA3."
            "WEP" -> return "WEP mudah dibobol. Pakai WPA2 atau WPA3."
        }
        d.rssi?.let { if (it <= WEAK_DBM) return "Sinyal lemah ($it dBm). Dekatkan HP ke router." }
        lteTip(live)?.let { return it }
        val ch = d.channel
        val mhz = d.freqMhz
        if (ch != null && mhz != null) return channelTip(ch, mhz, others)
        return null
    }
}

/** Pembaca Lapis 1. [read] tidak pernah melempar. Hasil pindai WiFi sekitar disimpan beberapa detik agar hemat. */
internal class WifiStatusReader(ctx: Context) {
    private val app = ctx.applicationContext
    private val cm = app.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private val wifi = app.getSystemService(Context.WIFI_SERVICE) as? WifiManager

    private var scanAt = 0L
    private var scan: List<ScanResult> = emptyList()

    /** WiFi sekitar dari pindai terakhir (tanpa WiFi yang sedang dipakai); dipakai untuk saran kanal. */
    var neighbors: List<Neighbor> = emptyList()
        private set

    fun read(): WifiDetail = try { readNow() } catch (_: Exception) { WifiDetail.NONE }

    @Suppress("DEPRECATION")
    private fun wifiNetwork(): Network? = cm.allNetworks.firstOrNull {
        val c = cm.getNetworkCapabilities(it)
        c != null && !c.hasTransport(NetworkCapabilities.TRANSPORT_VPN) && c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
    }

    @Suppress("DEPRECATION")
    private fun readNow(): WifiDetail {
        val net = wifiNetwork() ?: return WifiDetail.NONE
        val info = wifi?.connectionInfo
        val name = Fmt.ssid(info?.ssid)
        val cause = if (name != null) null else when {
            app.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED ->
                WifiHidden.PERMISSION
            !locationOn() -> WifiHidden.LOCATION_OFF
            else -> WifiHidden.OTHER
        }

        val bssid = info?.bssid?.takeIf { it.isNotEmpty() && it != "02:00:00:00:00:00" }
        val mhz = info?.frequency?.takeIf { it > 0 }
        val results = scanResults()
        val mine = if (bssid == null) null else results.firstOrNull { it.BSSID.equals(bssid, ignoreCase = true) }
        neighbors = nearby(results, bssid)

        val std = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) info?.wifiStandard else null
        val rx = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) info?.rxLinkSpeedMbps?.takeIf { it > 0 } else null
        val tx = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) info?.txLinkSpeedMbps?.takeIf { it > 0 } else null
        val rssi = info?.rssi?.takeIf { it in -126..-1 }

        val lp = cm.getLinkProperties(net)
        val v4 = lp?.linkAddresses?.firstOrNull { it.address is Inet4Address }
        val gw = lp?.routes?.firstOrNull { it.isDefaultRoute && it.gateway is Inet4Address }
            ?.gateway?.hostAddress?.substringBefore('%')
        val dns = lp?.dnsServers?.mapNotNull { it.hostAddress?.substringBefore('%') }?.distinct() ?: emptyList()
        val secType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) info?.currentSecurityType else null

        return WifiDetail(
            onWifi = true,
            ssid = name,
            hiddenReason = cause?.let { WifiFix.reason(it) },
            hiddenCause = cause,
            bssid = bssid,
            band = mhz?.let { Fmt.band(it) },
            freqMhz = mhz,
            channel = mhz?.let { WifiFmt.channel(it) },
            width = WifiFmt.width(mine?.channelWidth),
            standard = WifiFmt.standard(std),
            security = WifiFmt.security(mine?.capabilities) ?: WifiFmt.securityType(secType),
            linkMbps = info?.linkSpeed?.takeIf { it > 0 },
            rxMbps = rx,
            txMbps = tx,
            rssi = rssi,
            ip = v4?.address?.hostAddress,
            prefix = v4?.prefixLength,
            gateway = gw,
            dns = dns,
        )
    }

    /** Lokasi HP menyala? Tanpa ini Android tidak memberi nama WiFi maupun daftar WiFi sekitar. */
    private fun locationOn(): Boolean = try {
        val lm = app.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) lm.isLocationEnabled
        else lm.isProviderEnabled(LocationManager.GPS_PROVIDER) || lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
    } catch (_: Exception) {
        true
    }

    /** Hasil pindai terakhir milik Android (tidak memicu pindai baru, yang dibatasi sistem dan boros baterai). */
    @Suppress("DEPRECATION")
    private fun scanResults(): List<ScanResult> {
        val now = SystemClock.elapsedRealtime()
        if (now - scanAt >= SCAN_TTL_MS) {
            scanAt = now
            scan = try { wifi?.scanResults?.toList() ?: emptyList() } catch (_: Exception) { emptyList() }
        }
        return scan
    }

    private fun nearby(results: List<ScanResult>, mine: String?): List<Neighbor> {
        val nowUs = SystemClock.elapsedRealtimeNanos() / 1000L
        return results.mapNotNull { r ->
            if (nowUs - r.timestamp > MAX_AGE_US) return@mapNotNull null     // pindai terlalu lama: abaikan
            if (mine != null && r.BSSID.equals(mine, ignoreCase = true)) return@mapNotNull null
            val ch = WifiFmt.channel(r.frequency) ?: return@mapNotNull null
            Neighbor(ch, r.frequency, r.BSSID ?: "")
        }
    }

    companion object {
        private const val SCAN_TTL_MS = 5_000L
        private const val MAX_AGE_US = 10L * 60L * 1_000_000L
    }
}
