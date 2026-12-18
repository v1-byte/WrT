package com.frostbyte.wrt.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.net.ProxyInfo
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import androidx.core.app.NotificationCompat
import com.frostbyte.wrt.MainActivity
import com.frostbyte.wrt.R
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong

/** Status VPN yang dibaca MainActivity (lewat channel) untuk ditampilkan di Flutter. */
object WrtVpnState {
    @Volatile var running = false
    @Volatile var dns: List<String> = emptyList()
    @Volatile var proxy: String? = null
    @Volatile var fullTunnel = false
    @Volatile var lastError: String? = null
    val queries = AtomicLong(0)
    val failures = AtomicLong(0)

    fun snapshot(): Map<String, Any?> {
        val engineRunning = if (fullTunnel) {
            try { Tun2SocksBridge.TProxyIsRunning() } catch (_: Throwable) { false }
        } else {
            false
        }
        return mapOf(
            "running" to (running && (!fullTunnel || engineRunning)),
            "dns" to dns,
            "proxy" to proxy,
            "fullTunnel" to fullTunnel,
            "engineRunning" to engineRunning,
            "error" to lastError,
            "queries" to queries.get(),
            "failures" to failures.get()
        )
    }
}

/**
 * VPN lokal WRT memiliki dua jalur.
 * - Dengan SOCKS5, Hev tun2socks meneruskan rute IPv4 dan IPv6 bawaan ke proxy.
 *   UID WRT sendiri dikecualikan agar koneksi ke server SOCKS5 tidak berputar.
 * - Tanpa SOCKS5, fitur lama hanya mengalihkan paket DNS IPv4 UDP/53 ke resolver
 *   pilihan dan dapat memasang proxy HTTP sistem Android 10+.
 * SOCKS5 server harus mengizinkan koneksi; dukungan UDP bergantung pada server.
 */
class WrtVpnService : VpnService() {
    companion object {
        const val ACTION_START = "com.frostbyte.wrt.vpn.START"
        const val ACTION_STOP = "com.frostbyte.wrt.vpn.STOP"
        const val EXTRA_DNS = "dns"
        const val EXTRA_PROXY_HOST = "proxyHost"
        const val EXTRA_PROXY_PORT = "proxyPort"
        const val EXTRA_PROXY_USERNAME = "proxyUsername"
        const val EXTRA_PROXY_PASSWORD = "proxyPassword"
        const val EXTRA_FULL_TUNNEL = "fullTunnel"

        private const val TUN_ADDRESS = "10.77.0.2"
        private const val FAKE_DNS = "10.77.0.1"
        private const val FULL_TUN_IPV4 = "198.18.0.1"
        private const val FULL_TUN_IPV6 = "fc00::1"
        private const val FULL_TUN_MTU = 1500
        private const val CHANNEL_ID = "wrt_vpn"
        private const val NOTIF_ID = 4107
        private val IPV4 = Regex("^(25[0-5]|2[0-4]\\d|1\\d\\d|[1-9]?\\d)(\\.(25[0-5]|2[0-4]\\d|1\\d\\d|[1-9]?\\d)){3}$")
    }

    private var tun: ParcelFileDescriptor? = null
    private var reader: Thread? = null
    private var pool: ExecutorService? = null
    private var engineStarted = false
    private var tunnelConfig: File? = null
    private val fakeDnsBytes = byteArrayOf(10, 77, 0, 1)

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || intent.action == ACTION_STOP) {
            teardown()
            stopForeground(true)
            stopSelf()
            return START_NOT_STICKY
        }
        val dns = (intent.getStringArrayListExtra(EXTRA_DNS) ?: arrayListOf())
            .map { it.trim() }
            .filter { IPV4.matches(it) }
        val proxyHost = intent.getStringExtra(EXTRA_PROXY_HOST)?.trim()?.takeIf { it.isNotEmpty() }
        val proxyPort = intent.getIntExtra(EXTRA_PROXY_PORT, 0)
        val fullTunnel = intent.getBooleanExtra(EXTRA_FULL_TUNNEL, false)
        val username = intent.getStringExtra(EXTRA_PROXY_USERNAME) ?: ""
        val password = intent.getStringExtra(EXTRA_PROXY_PASSWORD) ?: ""
        if (dns.isEmpty()) {
            WrtVpnState.lastError = "Tidak ada server DNS yang valid (hanya IPv4)."
            teardown()
            stopForeground(true)
            stopSelf()
            return START_NOT_STICKY
        }
        if (fullTunnel && (proxyHost == null || proxyPort !in 1..65535)) {
            WrtVpnState.lastError = "Terowongan penuh membutuhkan proxy SOCKS5 yang valid."
            teardown()
            stopForeground(true)
            stopSelf()
            return START_NOT_STICKY
        }
        startForeground(NOTIF_ID, buildNotification(dns, proxyHost, proxyPort, fullTunnel))
        startTunnel(dns, proxyHost, proxyPort, username, password, fullTunnel)
        return START_NOT_STICKY
    }

    private fun startTunnel(
        dns: List<String>,
        proxyHost: String?,
        proxyPort: Int,
        username: String,
        password: String,
        fullTunnel: Boolean
    ) {
        teardown()
        WrtVpnState.lastError = null
        WrtVpnState.queries.set(0)
        WrtVpnState.failures.set(0)
        try {
            val b = Builder().setSession("WRT").setMtu(FULL_TUN_MTU)
            if (fullTunnel) {
                b.addAddress(FULL_TUN_IPV4, 32)
                    .addRoute("0.0.0.0", 0)
                    .addAddress(FULL_TUN_IPV6, 128)
                    .addRoute("::", 0)
                dns.forEach { b.addDnsServer(it) }
                // The native engine's upstream sockets share this UID; excluding WRT
                // prevents its SOCKS connection from looping back into its own TUN.
                b.addDisallowedApplication(packageName)
                b.setBlocking(false)
            } else {
                b.addAddress(TUN_ADDRESS, 32)
                    .addRoute(FAKE_DNS, 32)
                    .addDnsServer(FAKE_DNS)
                    .setBlocking(true)
            }

            // Proxy sistem hanya untuk jalur lama. Full-tunnel memakai SOCKS5 langsung.
            val useSystemProxy = !fullTunnel && proxyHost != null && proxyPort in 1..65535 &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
            if (useSystemProxy) {
                b.setHttpProxy(ProxyInfo.buildDirectProxy(proxyHost!!, proxyPort))
            }
            val fd = b.establish()
            if (fd == null) {
                WrtVpnState.lastError = "Izin VPN belum diberikan."
                stopForeground(true)
                stopSelf()
                return
            }
            tun = fd
            WrtVpnState.dns = dns
            WrtVpnState.proxy = if (fullTunnel || useSystemProxy) "$proxyHost:$proxyPort" else null
            WrtVpnState.fullTunnel = fullTunnel

            if (fullTunnel) {
                val config = File(cacheDir, "wrt-tun2socks.conf")
                config.writeText(buildSocksConfig(proxyHost!!, proxyPort, username, password))
                tunnelConfig = config
                val started = Tun2SocksBridge.TProxyStartService(config.absolutePath, fd.fd)
                if (!started) {
                    WrtVpnState.lastError = "Mesin tun2socks gagal dimulai."
                    teardown()
                    stopForeground(true)
                    stopSelf()
                    return
                }
                engineStarted = true
            } else {
                val upstream = dns.map { InetAddress.getByName(it) }
                pool = Executors.newFixedThreadPool(4)
                reader = Thread({ readLoop(fd, upstream) }, "wrt-vpn-dns").also { it.start() }
            }
            WrtVpnState.running = true
        } catch (e: Throwable) {
            WrtVpnState.lastError = e.message ?: e.javaClass.simpleName
            teardown()
            stopForeground(true)
            stopSelf()
        }
    }

    /** Escape a YAML double-quoted scalar so credentials cannot corrupt the config. */
    private fun yamlQuote(value: String): String = buildString {
        append('"')
        value.forEach { c ->
            when (c) {
                '\\' -> append("\\\\")
                '"' -> append("\\\"")
                '\n' -> append("\\n")
                '\r' -> append("\\r")
                '\t' -> append("\\t")
                else -> if (c.code < 0x20) append("\\u%04x".format(c.code)) else append(c)
            }
        }
        append('"')
    }

    private fun buildSocksConfig(host: String, port: Int, username: String, password: String): String =
        buildString {
            append("tunnel:\n  mtu: $FULL_TUN_MTU\n  ipv4: $FULL_TUN_IPV4\n")
            append("  ipv6: '$FULL_TUN_IPV6'\n  icmp: 'off'\n")
            append("socks5:\n  address: ${yamlQuote(host)}\n  port: $port\n  udp: 'udp'\n")
            if (username.isNotEmpty() || password.isNotEmpty()) {
                append("  username: ${yamlQuote(username)}\n  password: ${yamlQuote(password)}\n")
            }
        }

    private fun readLoop(fd: ParcelFileDescriptor, upstream: List<InetAddress>) {
        val input = FileInputStream(fd.fileDescriptor)
        val output = FileOutputStream(fd.fileDescriptor)
        val buf = ByteArray(32767)
        try {
            while (!Thread.currentThread().isInterrupted) {
                val n = input.read(buf)
                if (n < 0) break
                if (n == 0) continue
                val q = DnsPacket.parse(buf, n, fakeDnsBytes) ?: continue
                try {
                    pool?.execute { answer(q, upstream, output) }
                } catch (_: Exception) {
                    break // pool sudah ditutup
                }
            }
        } catch (_: Exception) {
            // tun ditutup saat berhenti
        }
    }

    private fun answer(q: DnsPacket.Query, upstream: List<InetAddress>, out: FileOutputStream) {
        WrtVpnState.queries.incrementAndGet()
        for (server in upstream) {
            var sock: DatagramSocket? = null
            try {
                sock = DatagramSocket()
                if (!protect(sock)) continue
                sock.soTimeout = 2500
                sock.send(DatagramPacket(q.dnsPayload, q.dnsPayload.size, server, 53))
                val rb = ByteArray(4096)
                val rp = DatagramPacket(rb, rb.size)
                sock.receive(rp)
                val pkt = DnsPacket.buildResponse(q, fakeDnsBytes, rb, rp.length)
                synchronized(out) { out.write(pkt) }
                return
            } catch (_: Exception) {
                // coba server berikutnya
            } finally {
                try { sock?.close() } catch (_: Exception) {}
            }
        }
        WrtVpnState.failures.incrementAndGet()
    }

    private fun teardown() {
        WrtVpnState.running = false
        WrtVpnState.dns = emptyList()
        WrtVpnState.proxy = null
        WrtVpnState.fullTunnel = false
        if (engineStarted) {
            try { Tun2SocksBridge.TProxyStopService() } catch (_: Throwable) {}
            engineStarted = false
        }
        try { reader?.interrupt() } catch (_: Exception) {}
        reader = null
        try { pool?.shutdownNow() } catch (_: Exception) {}
        pool = null
        try { tun?.close() } catch (_: Exception) {}
        tun = null
        try { tunnelConfig?.delete() } catch (_: Exception) {}
        tunnelConfig = null
    }

    override fun onRevoke() {
        teardown()
        stopForeground(true)
        stopSelf()
    }

    override fun onDestroy() {
        teardown()
        super.onDestroy()
    }

    private fun buildNotification(
        dns: List<String>,
        proxyHost: String?,
        proxyPort: Int,
        fullTunnel: Boolean
    ): Notification {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "VPN WRT", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val stop = PendingIntent.getService(
            this, 1,
            Intent(this, WrtVpnService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val title = if (fullTunnel) "VPN WRT · terowongan SOCKS5 aktif" else "VPN WRT aktif"
        val detail = if (fullTunnel) "Rute IPv4/IPv6 (kecuali WRT) · $proxyHost:$proxyPort"
            else "DNS ${dns.joinToString(", ")}" +
                if (proxyHost != null && proxyPort in 1..65535) " · proxy $proxyHost:$proxyPort" else ""
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_wrt)
            .setContentTitle(title)
            .setContentText(detail)
            .setContentIntent(open)
            .addAction(0, "Matikan", stop)
            .setOngoing(true)
            .build()
    }
}
