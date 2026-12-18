package com.frostbyte.wrt.overlay

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.TrafficStats
import android.net.wifi.WifiManager
import android.os.Build
import android.os.SystemClock

/**
 * Membaca kekuatan sinyal dan kecepatan jaringan saat ini untuk badge W Engine.
 * Dipanggil tiap detik dari [OverlayService]; tidak menyimpan apa pun di luar
 * dua pembacaan terakhir untuk menghitung kecepatan.
 *
 * Sumber:
 *  - Wi-Fi   : WifiManager.connectionInfo.rssi (dBm), cadangan NetworkCapabilities.
 *  - Seluler : NetworkCapabilities.signalStrength (Android 10+).
 *  - Bila VPN aktif (mis. VPN lokal WRT), jaringan fisik di bawahnya yang dibaca,
 *    bukan jaringan VPN yang tidak punya sinyal.
 */
internal class SignalSampler(ctx: Context) {
    private val app = ctx.applicationContext
    private val cm = app.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private val wifi = app.getSystemService(Context.WIFI_SERVICE) as? WifiManager

    private var lastRx = -1L
    private var lastAt = 0L
    private var down = 0L
    private var up = 0L
    private var lastTx = -1L

    fun sample(device: String): WEngineView.Snapshot {
        return try {
            read(device)
        } catch (_: Exception) {
            WEngineView.Snapshot(device, "", -1, null, 0L, 0L, false)
        }
    }

    private fun read(device: String): WEngineView.Snapshot {
        val active = cm.activeNetwork
        val activeCaps = active?.let { cm.getNetworkCapabilities(it) }
        if (active == null || activeCaps == null) {
            resetSpeed()
            return WEngineView.Snapshot(device, "", 0, null, 0L, 0L, false)
        }
        val vpn = activeCaps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
        val caps = if (vpn) physicalCaps() ?: activeCaps else activeCaps

        val isWifi = caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
        val isCell = caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)
        val isLan = caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
        val link = when {
            isWifi -> "Wi-Fi"
            isCell -> "Seluler"
            isLan -> "LAN"
            vpn -> "VPN"
            else -> "Online"
        }

        var dbm: Int? = null
        if (isWifi) dbm = wifiRssi()
        if (dbm == null && (isWifi || isCell) && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val s = caps.signalStrength
            if (s != Int.MIN_VALUE && s in -140..-1) dbm = s
        }
        val level = when {
            dbm != null -> levelFromDbm(dbm, cellular = !isWifi)
            isLan -> 4
            else -> -1
        }

        updateSpeed(halve = vpn)
        return WEngineView.Snapshot(device, link, level, dbm, down, up, true)
    }

    /** Jaringan fisik (bukan VPN) yang punya internet; utamakan yang tervalidasi. */
    @Suppress("DEPRECATION")
    private fun physicalCaps(): NetworkCapabilities? {
        var best: NetworkCapabilities? = null
        for (n: Network in cm.allNetworks) {
            val c = cm.getNetworkCapabilities(n) ?: continue
            if (c.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) continue
            if (!c.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) continue
            val better = best == null ||
                (c.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) &&
                    !best.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED))
            if (better) best = c
        }
        return best
    }

    @Suppress("DEPRECATION")
    private fun wifiRssi(): Int? = try {
        val r = wifi?.connectionInfo?.rssi
        if (r != null && r in -126..-1) r else null // -127 = nilai tidak valid
    } catch (_: Exception) {
        null // izin ACCESS_WIFI_STATE ditolak / layanan tidak ada
    }

    private fun resetSpeed() {
        lastRx = -1L; lastTx = -1L; lastAt = 0L; down = 0L; up = 0L
    }

    /**
     * Kecepatan dari selisih penghitung byte seluruh perangkat, dihaluskan sedikit
     * supaya angka terbaca. Saat VPN aktif, byte terhitung dua kali (antarmuka
     * tun + antarmuka fisik), jadi hasilnya dibagi dua.
     */
    private fun updateSpeed(halve: Boolean) {
        val now = SystemClock.elapsedRealtime()
        val rx = TrafficStats.getTotalRxBytes()
        val tx = TrafficStats.getTotalTxBytes()
        if (rx == TrafficStats.UNSUPPORTED.toLong() || tx == TrafficStats.UNSUPPORTED.toLong()) {
            down = 0L; up = 0L
            return
        }
        if (lastRx >= 0 && now > lastAt && rx >= lastRx && tx >= lastTx) {
            val dt = (now - lastAt) / 1000.0
            var d = (rx - lastRx) / dt
            var u = (tx - lastTx) / dt
            if (halve) { d /= 2.0; u /= 2.0 }
            down = (d * 0.65 + down * 0.35).toLong()
            up = (u * 0.65 + up * 0.35).toLong()
        }
        lastRx = rx; lastTx = tx; lastAt = now
    }

    companion object {
        /** dBm -> 1..4 batang. Ambang Wi-Fi lebih longgar dari seluler. */
        fun levelFromDbm(dbm: Int, cellular: Boolean): Int =
            if (cellular) when {
                dbm >= -85 -> 4
                dbm >= -95 -> 3
                dbm >= -105 -> 2
                else -> 1
            } else when {
                dbm >= -55 -> 4
                dbm >= -65 -> 3
                dbm >= -75 -> 2
                else -> 1
            }
    }
}
