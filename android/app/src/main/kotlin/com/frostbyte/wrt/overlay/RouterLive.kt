package com.frostbyte.wrt.overlay

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import java.io.IOException
import java.net.ConnectException
import java.net.InetSocketAddress
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/*
 * Bagian WiFi di kolom W-Enggine, LAPIS 2: data dari router TANPA sandi.
 *
 * Banyak router Huawei HiLink membuka sebagian status tanpa login (/api/monitoring/status, dll). Ini bergantung
 * firmware, jadi tiap alamat dicoba sendiri-sendiri:
 *  - dijawab        -> dipakai;
 *  - minta login    -> dilewati diam-diam (TIDAK PERNAH login dan TIDAK PERNAH meminta sandi untuk menampilkan data);
 *  - tidak dikenal  -> dianggap bukan HiLink.
 * Bila jumlah perangkat tidak didapat dari router, dihitung kasar dengan memindai jaringan lokal: hasilnya
 * "±N perangkat aktif" (perangkat yang sedang tidur tidak terhitung, jadi tidak akurat).
 *
 * Hanya bicara ke alamat router yang diizinkan ([RouterHost]) lewat jaringan Wi-Fi, tanpa proxy dan tanpa VPN WRT.
 * Pemindaian hanya ke alamat pribadi (10.x, 172.16-31.x, 192.168.x), paling banyak satu subnet /24.
 */

/** Mengapa router tidak memberi data apa pun. Null = router menjawab (atau belum ditanya). */
internal enum class RouterNote {
    /** Menjawab, tapi bukan seperti HiLink: firmware lain, tidak ada data terbuka. */
    NOT_HILINK,
    /** Tidak menjawab sama sekali (habis waktu / ditolak jaringan). */
    UNREACHABLE,
    /** Gateway bukan salah satu alamat router yang diizinkan ([RouterHost.ALLOWED]); tidak ditanya. */
    UNKNOWN_ADDRESS,
}

/** Hasil satu putaran Lapis 2. Nilai null = router tidak memberikannya. */
internal data class RouterLive(
    /** Gateway yang ditanya; berganti WiFi = data lama dibuang. */
    val gateway: String? = null,
    /** Router menjawab seperti HiLink pada setidaknya satu alamat. */
    val hilink: Boolean = false,
    /** Ada alamat yang menolak karena butuh login (data itu dilewati). */
    val locked: Boolean = false,
    val devices: Int? = null,
    /** True = [devices] hasil pemindaian ("±N"), bukan hitungan router. */
    val devicesApprox: Boolean = false,
    val operator: String? = null,
    val netType: String? = null,
    val bars: Int? = null,
    val maxBars: Int = 5,
    val rsrp: Int? = null,
    val sinr: Int? = null,
    val downBps: Long? = null,
    val upBps: Long? = null,
    val sessionDown: Long? = null,
    val sessionUp: Long? = null,
    val monthDown: Long? = null,
    val monthUp: Long? = null,
    /** Alamat API yang butuh login; dilewati sampai ada percobaan ulang berkala. */
    val lockedPaths: Set<String> = emptySet(),
    /** Sebab tidak ada data; juga ingatan agar router yang bukan HiLink tidak ditanya tiap 5 detik. */
    val note: RouterNote? = null,
)

/** Pembaca jawaban HiLink yang terbuka. Murni: hanya mengurai teks XML. */
internal object HiLinkLive {
    const val STATUS = "/api/monitoring/status"
    const val TRAFFIC = "/api/monitoring/traffic-statistics"
    const val MONTH = "/api/monitoring/month-statistics"
    const val PLMN = "/api/net/current-plmn"
    const val SIGNAL = "/api/device/signal"

    /** "-95dBm" -> -95, "10dB" -> 10, "" -> null. */
    fun num(s: String?): Int? = s?.let { Regex("-?\\d+").find(it)?.value?.toIntOrNull() }

    fun long(xml: String, tag: String): Long? = HiLinkXml.get(xml, tag)?.trim()?.toLongOrNull()

    fun int(xml: String, tag: String): Int? = num(HiLinkXml.get(xml, tag))

    /** Jenis jaringan dari CurrentNetworkTypeEx (diutamakan) atau CurrentNetworkType. Kode tak dikenal ditampilkan apa adanya. */
    fun networkType(ex: String?, basic: String?): String? {
        val code = ex?.takeIf { it.isNotEmpty() } ?: basic?.takeIf { it.isNotEmpty() } ?: return null
        return when (code) {
            "0" -> "Tanpa layanan"
            "1", "2", "3" -> "2G"
            "4", "5", "6", "7", "8", "9", "10", "11", "12", "17", "18", "41", "42", "43", "44", "45", "46", "61", "62", "63", "64", "65" -> "3G"
            "19", "101" -> "4G"
            "1011" -> "4G+"
            else -> "Kode $code"
        }
    }

    /** Operator: nama dari router bila ada; bila kosong, dari kode MCC-MNC Indonesia yang umum. */
    fun operator(xml: String?): String? {
        if (xml == null) return null
        val name = HiLinkXml.get(xml, "FullName")?.takeIf { it.isNotEmpty() }
            ?: HiLinkXml.get(xml, "ShortName")?.takeIf { it.isNotEmpty() }
        if (name != null) return name
        return when (HiLinkXml.get(xml, "Numeric")) {
            "51010" -> "Telkomsel"
            "51001", "51021" -> "Indosat"
            "51011", "51008" -> "XL"
            "51089" -> "Tri"
            "51009" -> "Smartfren"
            else -> null
        }
    }
}

/** Teks tiap baris Lapis 2 dari [RouterLive]. Murni. */
internal object RouterRows {
    private const val DASH = "—"

    fun devices(l: RouterLive?): String {
        if (l == null) return DASH
        val n = l.devices ?: return DASH
        return if (l.devicesApprox) "±$n perangkat aktif" else "$n terhubung"
    }

    fun lte(l: RouterLive?): String {
        if (l == null) return DASH
        val parts = mutableListOf<String>()
        l.operator?.let { parts += it }
        l.netType?.let { parts += it }
        l.bars?.let { parts += "$it/${l.maxBars}" }
        l.rsrp?.let { parts += "$it dBm" }
        l.sinr?.let { parts += "SINR $it dB" }
        if (parts.isNotEmpty()) return parts.joinToString(" · ")
        if (l.locked) return "Router minta login"
        return when (l.note) {
            RouterNote.NOT_HILINK -> "Router ini tidak membuka data tanpa sandi"
            RouterNote.UNREACHABLE -> "Router tidak menjawab"
            RouterNote.UNKNOWN_ADDRESS -> "Alamat router tidak didukung"
            null -> DASH
        }
    }

    /** Warna baris 4G dari RSRP, ambang sama dengan batang sinyal seluler W-Enggine. */
    fun lteTone(l: RouterLive?): Tone = when (l?.rsrp?.let { SignalSampler.levelFromDbm(it, cellular = true) }) {
        null -> Tone.NORMAL
        1 -> Tone.BAD
        2 -> Tone.WARN
        else -> Tone.GOOD
    }

    /** Dua baris: kecepatan saat ini, lalu pemakaian data. Baris yang tidak ada dibuang. */
    fun data(l: RouterLive?): String {
        if (l == null) return DASH
        val lines = mutableListOf<String>()
        if (l.downBps != null || l.upBps != null) {
            lines += "↓ ${WEngineView.fmtRate(l.downBps ?: 0L)} · ↑ ${WEngineView.fmtRate(l.upBps ?: 0L)}"
        }
        if (l.monthDown != null || l.monthUp != null) {
            lines += "Bulan ini ↓ ${WifiFmt.size(l.monthDown ?: 0L)} · ↑ ${WifiFmt.size(l.monthUp ?: 0L)}"
        } else if (l.sessionDown != null || l.sessionUp != null) {
            lines += "Sesi ↓ ${WifiFmt.size(l.sessionDown ?: 0L)} · ↑ ${WifiFmt.size(l.sessionUp ?: 0L)}"
        }
        if (lines.isNotEmpty()) return lines.joinToString("\n")
        return if (l.locked) "Router minta login" else DASH
    }
}

/** Perkiraan jumlah perangkat dengan memeriksa tiap alamat di subnet. Bagian murni dipisah agar bisa diuji. */
internal object LanScan {
    private fun parse(ip: String): IntArray? {
        val p = ip.trim().split('.')
        if (p.size != 4) return null
        val n = p.map { it.toIntOrNull() ?: return null }
        return if (n.all { it in 0..255 }) n.toIntArray() else null
    }

    fun isPrivate(ip: String): Boolean {
        val a = parse(ip) ?: return false
        return a[0] == 10 || (a[0] == 172 && a[1] in 16..31) || (a[0] == 192 && a[1] == 168)
    }

    /**
     * Alamat yang diperiksa: seisi subnet milik [ownIp] (panjang awalan [prefix]), tanpa alamat sendiri.
     * Subnet lebih besar dari /24 dipersempit ke /24 di sekitar alamat sendiri. Null bila bukan alamat pribadi.
     */
    fun hosts(ownIp: String?, prefix: Int?): List<String>? {
        if (ownIp == null || !isPrivate(ownIp)) return null
        val a = parse(ownIp) ?: return null
        val eff = (prefix ?: 24).coerceIn(24, 30)
        val own = (a[0] shl 24) or (a[1] shl 16) or (a[2] shl 8) or a[3]
        val mask = (-1 shl (32 - eff))
        val net = own and mask
        val bcast = net or mask.inv()
        val out = ArrayList<String>()
        var x = net + 1
        while (x < bcast) {
            if (x != own) out += "${(x ushr 24) and 255}.${(x ushr 16) and 255}.${(x ushr 8) and 255}.${x and 255}"
            x++
        }
        return out
    }

    /** Perangkat WiFi = yang hidup selain router dan HP ini, ditambah HP ini sendiri. */
    fun estimate(alive: Collection<String>, gateway: String?): Int = alive.count { it != gateway } + 1

    /** Periksa semua [hosts] sekaligus (utas terbatas). [probe] true = alamat itu hidup. */
    fun sweep(hosts: List<String>, threads: Int = 24, probe: (String) -> Boolean): List<String> {
        if (hosts.isEmpty()) return emptyList()
        val pool = Executors.newFixedThreadPool(threads.coerceIn(1, 64))
        try {
            val jobs = hosts.map { ip -> pool.submit(Callable { if (probe(ip)) ip else null }) }
            val out = ArrayList<String>()
            for (j in jobs) {
                try { j.get(10, TimeUnit.SECONDS)?.let { out += it } } catch (_: Exception) { }
            }
            return out
        } finally {
            pool.shutdownNow()
        }
    }

    /**
     * Satu alamat dianggap hidup bila ada yang menjawab sambungan TCP: tersambung, atau ditolak (RST datang dari
     * perangkat yang menyala). Tidak ada jawaban = tidur, mati, atau menyembunyikan diri.
     */
    fun alive(net: Network, ip: String, timeoutMs: Int = 250): Boolean {
        for (port in intArrayOf(80, 443)) {
            val s = try { net.socketFactory.createSocket() } catch (_: Exception) { return false }
            try {
                s.connect(InetSocketAddress(ip, port), timeoutMs)
                return true
            } catch (e: ConnectException) {
                if (e.message?.contains("refused", ignoreCase = true) == true ||
                    e.message?.contains("ECONNREFUSED", ignoreCase = true) == true
                ) return true
                // ConnectException lain (jaringan tak terjangkau): coba port berikutnya
            } catch (_: IOException) {
                // habis waktu / tak ada rute: coba port berikutnya
            } finally {
                try { s.close() } catch (_: Exception) { }
            }
        }
        return false
    }
}

/** Pintu masuk Lapis 2. Memblokir: panggil dari thread latar. Tidak pernah login, tidak pernah melempar. */
internal object RouterOpen {
    /** Satu sesi bertanya: mencatat alamat mana yang menjawab, minta login, atau router tidak terjangkau. */
    private class Probe(private val c: RouterClient, private val skip: Set<String>) {
        var hilink = false
        var unreachable = false
        var unsupported = false
        val locked = LinkedHashSet<String>()

        fun get(path: String): String? {
            if (unreachable || unsupported || path in skip) return null
            return try {
                c.getOpen(path).also { hilink = true }
            } catch (e: RouterException) {
                val code = e.code
                when {
                    code != null && HiLinkError.needsLogin(code) -> { hilink = true; locked += path }
                    code != null -> hilink = true           // galat lain dari router HiLink: alamat ini saja yang gagal
                    !hilink -> unsupported = true           // belum pernah dijawab seperti HiLink: berhenti
                    // sudah terbukti HiLink: alamat ini saja yang tidak ada di firmware ini, lanjut ke berikutnya
                }
                null
            } catch (_: IOException) {
                unreachable = true
                null
            } catch (_: Exception) {
                null
            }
        }
    }

    private fun wifiNetwork(ctx: Context): Network? {
        val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        @Suppress("DEPRECATION")
        return cm.allNetworks.firstOrNull {
            val c = cm.getNetworkCapabilities(it)
            c != null && !c.hasTransport(NetworkCapabilities.TRANSPORT_VPN) && c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
        }
    }

    /**
     * @param gateway gateway WiFi saat ini; hanya alamat di [RouterHost.ALLOWED] yang ditanya soal HiLink.
     * @param prev hasil sebelumnya (data milik WiFi lain dibuang); dipakai untuk melewati alamat yang butuh login.
     * @param scanDue sudah waktunya memindai jaringan bila router tidak memberi jumlah perangkat.
     * @param retryLocked coba lagi alamat yang tadi minta login.
     */
    fun poll(
        ctx: Context, gateway: String?, ownIp: String?, prefix: Int?,
        prev: RouterLive?, scanDue: Boolean, retryLocked: Boolean,
    ): RouterLive {
        val old = prev?.takeIf { it.gateway == gateway }
        var live = RouterLive(gateway = gateway)
        val net = wifiNetwork(ctx) ?: return live

        val known = old?.note
        if (gateway != null && RouterHost.valid(gateway) && known != null && !retryLocked) {
            // Sudah diketahui tidak memberi data: tidak ditanya lagi tiap 5 detik, hanya saat percobaan ulang berkala.
            live = live.copy(note = known)
        } else if (gateway != null && RouterHost.valid(gateway)) {
            // Alamat yang tadi minta login dilewati, kecuali sedang waktunya mencoba lagi.
            val kept: Set<String> = if (retryLocked) emptySet() else (old?.lockedPaths ?: emptySet())
            val p = Probe(RouterClient(ctx, gateway, "admin", ""), kept)
            // Tanpa kata sandi: RouterClient tidak login bila sandi kosong.
            val st = p.get(HiLinkLive.STATUS)
            val tr = p.get(HiLinkLive.TRAFFIC)
            val ms = p.get(HiLinkLive.MONTH)
            val pl = p.get(HiLinkLive.PLMN)
            val sg = p.get(HiLinkLive.SIGNAL)
            live = live.copy(
                hilink = p.hilink,
                note = when {
                    p.hilink -> null
                    p.unreachable -> RouterNote.UNREACHABLE
                    else -> RouterNote.NOT_HILINK
                },
                locked = p.locked.isNotEmpty() || kept.isNotEmpty(),
                lockedPaths = p.locked + kept,
                devices = st?.let { HiLinkLive.int(it, "CurrentWifiUser") },
                bars = st?.let { HiLinkLive.int(it, "SignalIcon") },
                maxBars = st?.let { HiLinkLive.int(it, "maxsignal") }?.takeIf { it > 0 } ?: 5,
                netType = st?.let {
                    HiLinkLive.networkType(HiLinkXml.get(it, "CurrentNetworkTypeEx"), HiLinkXml.get(it, "CurrentNetworkType"))
                },
                operator = HiLinkLive.operator(pl),
                rsrp = sg?.let { HiLinkLive.int(it, "rsrp") },
                sinr = sg?.let { HiLinkLive.int(it, "sinr") },
                downBps = tr?.let { HiLinkLive.long(it, "CurrentDownloadRate") },
                upBps = tr?.let { HiLinkLive.long(it, "CurrentUploadRate") },
                sessionDown = tr?.let { HiLinkLive.long(it, "CurrentDownload") },
                sessionUp = tr?.let { HiLinkLive.long(it, "CurrentUpload") },
                monthDown = ms?.let { HiLinkLive.long(it, "CurrentMonthDownload") },
                monthUp = ms?.let { HiLinkLive.long(it, "CurrentMonthUpload") },
            )
        } else if (gateway != null) {
            live = live.copy(note = RouterNote.UNKNOWN_ADDRESS)
        }

        if (live.devices == null) {
            // Router tidak memberi jumlah perangkat: perkirakan dari pemindaian (jarang, karena lebih berat).
            if (scanDue) {
                val hosts = LanScan.hosts(ownIp, prefix)
                if (hosts != null) {
                    val alive = LanScan.sweep(hosts) { LanScan.alive(net, it) }
                    live = live.copy(devices = LanScan.estimate(alive, gateway), devicesApprox = true)
                }
            } else if (old?.devicesApprox == true) {
                live = live.copy(devices = old.devices, devicesApprox = true)
            }
        }
        return live
    }
}
