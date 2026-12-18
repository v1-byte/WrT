package com.frostbyte.wrt.overlay

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.os.Build
import com.frostbyte.wrt.vpn.WrtVpnState
import java.io.File

/**
 * Status tambahan di kolom W-Enggine: nama Wi-Fi, CPU, server (gateway, DNS, proxy WRT), Linux, dan Android.
 *
 * Bagian murni (parsing, pembulatan, teks) ada di [Fmt] supaya bisa diuji tanpa perangkat. [SystemStatus]
 * membaca perangkat dan tidak pernah melempar: nilai yang tidak bisa dibaca jadi teks yang menjelaskan sebabnya.
 */
internal object Fmt {
    /** "\"Rumah\"" -> "Rumah". Android memberi "<unknown ssid>" atau kosong bila nama tidak boleh dibaca. */
    fun ssid(raw: String?): String? {
        val s = raw?.trim()?.removeSurrounding("\"")?.trim() ?: return null
        if (s.isEmpty() || s.equals("<unknown ssid>", ignoreCase = true) || s == "0x") return null
        return s
    }

    fun band(mhz: Int): String? = when (mhz) {
        in 2400..2500 -> "2,4 GHz"
        in 4900..5900 -> "5 GHz"
        in 5925..7125 -> "6 GHz"
        else -> null
    }

    /** Baris pertama "cpu " di /proc/stat -> [total, idle]; null bila bentuknya tak dikenal. */
    fun parseCpuStat(text: String): LongArray? {
        val line = text.lineSequence().firstOrNull { it.startsWith("cpu ") } ?: return null
        val n = line.trim().split(Regex("\\s+")).drop(1).mapNotNull { it.toLongOrNull() }
        if (n.size < 4) return null
        // user nice system idle iowait irq softirq steal ...; idle sebenarnya = idle + iowait.
        val idle = n[3] + n.getOrElse(4) { 0L }
        return longArrayOf(n.take(8).sum(), idle)
    }

    /** Persen pemakaian dari dua pembacaan [parseCpuStat]; null bila belum ada selisih. */
    fun cpuPercent(prev: LongArray?, cur: LongArray?): Int? {
        if (prev == null || cur == null) return null
        val dt = cur[0] - prev[0]
        val di = cur[1] - prev[1]
        if (dt <= 0L || di < 0L) return null
        return (100.0 * (dt - di) / dt).toInt().coerceIn(0, 100)
    }

    fun ghz(khz: Long): String {
        val g = khz / 1_000_000.0
        return String.format(java.util.Locale.US, "%.2f", g).replace('.', ',') + " GHz"
    }

    /** "5.10.43-android12-9-ab" -> "5.10.43"; bentuk tak dikenal dikembalikan apa adanya. */
    fun kernel(osVersion: String?): String {
        val v = osVersion?.trim().orEmpty()
        if (v.isEmpty()) return "Tidak diketahui"
        return Regex("^\\d+(\\.\\d+){1,3}").find(v)?.value ?: v
    }

    fun androidLine(release: String?, api: Int): String = "${release?.ifBlank { null } ?: "?"} · API $api"

    fun list(items: List<String>, max: Int = 3): String =
        if (items.isEmpty()) "—" else items.take(max).joinToString(", ") +
            if (items.size > max) " +${items.size - max}" else ""
}

internal class SystemStatus(ctx: Context) {
    private val app = ctx.applicationContext
    private val cm = app.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private val wifi = app.getSystemService(Context.WIFI_SERVICE) as? WifiManager

    private var prevStat: LongArray? = null
    /** Persen CPU terakhir yang berhasil dihitung; null bila tidak terbaca (untuk warna di kolom). */
    var cpuPercent: Int? = null
        private set
    private var statReadable = true
    private var freqReadable = true
    private val cores = Runtime.getRuntime().availableProcessors()
    private val model: String by lazy { cpuModel() }

    /** Nama Wi-Fi, kecepatan tautan, dan pita; atau alasan kenapa tidak ada. */
    @Suppress("DEPRECATION")
    fun wifiLine(): String = try {
        val onWifi = physicalCaps()?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
        if (!onWifi) {
            "Tidak tersambung Wi‑Fi"
        } else {
            val info = wifi?.connectionInfo
            val name = Fmt.ssid(info?.ssid)
            val parts = mutableListOf<String>()
            if (name != null) parts.add(name) else parts.add(
                if (app.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED)
                    "Nama disembunyikan (izinkan Lokasi untuk WRT)"
                else "Nama disembunyikan (nyalakan Lokasi)"
            )
            val speed = info?.linkSpeed ?: -1
            if (speed > 0) parts.add("$speed Mbps")
            Fmt.band(info?.frequency ?: 0)?.let { parts.add(it) }
            parts.joinToString(" · ")
        }
    } catch (_: Exception) {
        "Tidak terbaca"
    }

    /** "23% · 8 inti · 1,80 GHz". Android 8+ menutup /proc/stat untuk aplikasi biasa; maka persen bisa tak ada. */
    fun cpuLine(): String {
        val parts = mutableListOf<String>()
        if (statReadable) {
            val cur = try { Fmt.parseCpuStat(File("/proc/stat").readText()) } catch (_: Exception) { null }
            if (cur == null && prevStat == null) statReadable = false
            cpuPercent = Fmt.cpuPercent(prevStat, cur)
            cpuPercent?.let { parts.add("$it%") }
            if (cur != null) prevStat = cur
        }
        parts.add("$cores inti")
        if (freqReadable) {
            val f = maxFreqKhz()
            if (f != null) parts.add(Fmt.ghz(f)) else freqReadable = false
        }
        val line = parts.filter { it.isNotBlank() }.joinToString(" · ")
        return if (model.isBlank()) line else "$line\n$model"
    }

    /** Nama chip dan arsitektur; tidak berubah selama berjalan, jadi cukup dibaca sekali. */
    private fun cpuModel(): String {
        val soc = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) Build.SOC_MODEL else ""
        val name = listOf(soc, Build.HARDWARE).firstOrNull { !it.isNullOrBlank() && !it.equals("unknown", true) }
        return listOfNotNull(name, Build.SUPPORTED_ABIS.firstOrNull()).joinToString(" · ")
    }

    /** Frekuensi tertinggi di antara inti yang saat ini dibaca; null bila sysfs ditutup. */
    private fun maxFreqKhz(): Long? {
        var best: Long? = null
        for (i in 0 until cores) {
            val v = try {
                File("/sys/devices/system/cpu/cpu$i/cpufreq/scaling_cur_freq").readText().trim().toLong()
            } catch (_: Exception) { continue }
            if (best == null || v > best) best = v
        }
        return best
    }

    fun gatewayLine(): String = try {
        val lp = physicalNet()?.let { cm.getLinkProperties(it) }
        val gw = lp?.routes?.firstOrNull { it.isDefaultRoute && it.gateway != null }?.gateway?.hostAddress
        gw?.substringBefore('%') ?: "—"
    } catch (_: Exception) { "—" }

    /** Server DNS; saat VPN WRT berjalan, yang dipakai adalah DNS pilihan WRT. */
    fun dnsLine(): String = try {
        if (WrtVpnState.running && WrtVpnState.dns.isNotEmpty()) {
            "WRT · " + Fmt.list(WrtVpnState.dns, 2)
        } else {
            val lp = physicalNet()?.let { cm.getLinkProperties(it) }
            Fmt.list(lp?.dnsServers?.mapNotNull { it.hostAddress?.substringBefore('%') } ?: emptyList())
        }
    } catch (_: Exception) { "—" }

    val proxyActive: Boolean get() = WrtVpnState.proxy != null

    /** DNS yang dipakai berasal dari VPN WRT (bukan DNS bawaan jaringan). */
    val dnsViaWrt: Boolean get() = WrtVpnState.running && WrtVpnState.dns.isNotEmpty()

    fun proxyLine(): String = WrtVpnState.proxy?.let { "$it" + if (WrtVpnState.fullTunnel) " · terowongan" else "" } ?: "Tidak ada"

    fun linuxLine(): String = "${Fmt.kernel(System.getProperty("os.version"))} · ${System.getProperty("os.arch") ?: ""}".trimEnd(' ', '·')

    fun androidLine(): String = Fmt.androidLine(Build.VERSION.RELEASE, Build.VERSION.SDK_INT)

    @Suppress("DEPRECATION")
    private fun physicalNet(): Network? {
        var best: Network? = null
        var bestOk = false
        for (n in cm.allNetworks) {
            val c = cm.getNetworkCapabilities(n) ?: continue
            if (c.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) continue
            if (!c.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) continue
            val ok = c.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
            if (best == null || (ok && !bestOk)) { best = n; bestOk = ok }
        }
        return best
    }

    private fun physicalCaps(): NetworkCapabilities? = physicalNet()?.let { cm.getNetworkCapabilities(it) }
}
