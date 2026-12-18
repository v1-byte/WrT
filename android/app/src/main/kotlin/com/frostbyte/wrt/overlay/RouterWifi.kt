package com.frostbyte.wrt.overlay

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.Proxy
import java.net.URL
import java.security.MessageDigest

/*
 * Kecepatan WiFi untuk router Huawei HiLink (halaman http://192.168.8.1/html/content.html).
 * Bagian murni (XML, sandi, rencana perubahan) dipisah dari klien jaringan supaya bisa diuji tanpa router.
 *
 * Prinsip keselamatan:
 *  - Hanya mengubah kolom yang SUDAH ADA di jawaban router; nilai lain dikirim balik apa adanya.
 *  - Nilai asli dicadangkan sebelum diubah, dan tombol "Kembalikan" memulihkannya.
 *  - Hanya bicara ke alamat router pribadi (lihat [RouterHost]) lewat jaringan Wi-Fi, tanpa proxy dan tanpa VPN WRT.
 */

/** Alamat router yang diizinkan. Harus sama dengan daftar di res/xml/network_security_config.xml. */
internal object RouterHost {
    const val DEFAULT = "192.168.8.1"
    val ALLOWED = listOf("192.168.8.1", "192.168.3.1", "192.168.1.1", "192.168.0.1", "192.168.100.1")

    fun valid(host: String?): Boolean = host != null && host.trim() in ALLOWED
    fun normalize(host: String?): String = host?.trim()?.takeIf { it in ALLOWED } ?: DEFAULT
}

/** Pembaca/penulis XML datar milik HiLink. Sengaja sederhana: jawaban router tidak memakai atribut. */
internal object HiLinkXml {
    private fun tagRe(tag: String) =
        Regex("<${Regex.escape(tag)}>(.*?)</${Regex.escape(tag)}>", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE))

    fun get(xml: String, tag: String): String? = tagRe(tag).find(xml)?.groupValues?.get(1)?.trim()

    fun count(xml: String, tag: String): Int = tagRe(tag).findAll(xml).count()

    fun has(xml: String, tag: String): Boolean = tagRe(tag).containsMatchIn(xml)

    /** Ganti isi semua kemunculan [tag] (router dua pita punya satu blok per SSID). */
    fun set(xml: String, tag: String, value: String): String =
        tagRe(tag).replace(xml) { m ->
            val open = m.value.substring(0, m.value.indexOf('>') + 1)
            val close = m.value.substring(m.value.lastIndexOf("</"))
            open + escape(value) + close
        }

    /** Kode galat `<error><code>…</code></error>`; null bila bukan jawaban galat. */
    fun errorCode(xml: String): Int? {
        if (!xml.contains("<error>", ignoreCase = true)) return null
        return get(xml, "code")?.toIntOrNull() ?: -1
    }

    fun isOk(xml: String): Boolean =
        Regex("<response>\\s*OK\\s*</response>", RegexOption.IGNORE_CASE).containsMatchIn(xml)

    /** Jawaban GET menjadi badan POST: buang deklarasi XML dan ganti akar <response> dengan <request>. */
    fun toRequest(xml: String): String {
        var s = xml.replace(Regex("<\\?xml[^>]*\\?>"), "").trim()
        s = s.replace(Regex("^<response>", RegexOption.IGNORE_CASE), "<request>")
            .replace(Regex("</response>\\s*$", RegexOption.IGNORE_CASE), "</request>")
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>$s"
    }

    fun escape(s: String) = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
}

/** Sandi login HiLink (password_type 4) dan sandi basis64 lama (password_type 0). */
internal object HiLinkAuth {
    private const val ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

    /** Basis64 sendiri karena minSdk 23 (java.util.Base64 baru ada di API 26) dan agar bisa diuji di JVM. */
    fun b64(bytes: ByteArray): String {
        val out = StringBuilder((bytes.size + 2) / 3 * 4)
        var i = 0
        while (i < bytes.size) {
            val b0 = bytes[i].toInt() and 0xff
            val b1 = if (i + 1 < bytes.size) bytes[i + 1].toInt() and 0xff else -1
            val b2 = if (i + 2 < bytes.size) bytes[i + 2].toInt() and 0xff else -1
            out.append(ALPHABET[b0 shr 2])
            out.append(ALPHABET[((b0 and 3) shl 4) or (if (b1 >= 0) b1 shr 4 else 0)])
            out.append(if (b1 >= 0) ALPHABET[((b1 and 15) shl 2) or (if (b2 >= 0) b2 shr 6 else 0)] else '=')
            out.append(if (b2 >= 0) ALPHABET[b2 and 63] else '=')
            i += 3
        }
        return out.toString()
    }

    fun b64(s: String) = b64(s.toByteArray(Charsets.UTF_8))

    fun sha256Hex(s: String): String =
        MessageDigest.getInstance("SHA-256").digest(s.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }

    /** base64(sha256hex(user + base64(sha256hex(sandi)) + token)) */
    fun passwordType4(user: String, password: String, token: String): String =
        b64(sha256Hex(user + b64(sha256Hex(password)) + token))

    fun passwordType0(password: String): String = b64(password)

    fun loginBody(user: String, hashed: String, type: Int): String =
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?><request><Username>${HiLinkXml.escape(user)}</Username>" +
            "<Password>$hashed</Password><password_type>$type</password_type></request>"
}

/** Pesan galat router dalam bahasa biasa. */
internal object HiLinkError {
    fun describe(code: Int): String = when (code) {
        108001, 108006 -> "Nama pengguna atau kata sandi router salah."
        108002 -> "Kata sandi router salah."
        108003 -> "Akun router sedang dipakai di perangkat lain."
        108007 -> "Terlalu banyak salah sandi; router mengunci login sementara. Tunggu beberapa menit."
        100002 -> "Router ini tidak mendukung pengaturan tersebut."
        100003, 100004 -> "Router meminta login. Isi kata sandi di Pengaturan WRT › Router."
        125001, 125002, 125003 -> "Sesi router habis atau ditolak."
        100005 -> "Router menolak perubahan itu."
        else -> "Router menjawab galat $code."
    }

    /** Kode yang berarti "login dulu / sesi habis": layak dicoba ulang setelah login. */
    fun needsLogin(code: Int) = code in setOf(100003, 100004, 125001, 125002, 125003)
}

/** Satu perubahan nilai yang akan dikirim. */
internal data class WifiChange(val tag: String, val from: String, val to: String)

/** Aturan "Percepat WiFi": hanya naikkan, tidak pernah menurunkan, dan hanya menyentuh kolom yang ada. */
internal object WifiBoost {
    const val TX_POWER = "WifiTxPwrPcnt"
    const val MODE = "WifiMode"
    const val CHANNEL = "WifiChannel"
    const val RESTART = "WifiRestart"

    private val SLOW_MODE = Regex("^b(/g)?$", RegexOption.IGNORE_CASE)

    fun plan(xml: String): List<WifiChange> {
        val out = mutableListOf<WifiChange>()
        HiLinkXml.get(xml, TX_POWER)?.let { v ->
            val n = v.toIntOrNull()
            if (n != null && n in 1..99) out += WifiChange(TX_POWER, v, "100")
        }
        HiLinkXml.get(xml, MODE)?.let { v ->
            if (SLOW_MODE.matches(v)) out += WifiChange(MODE, v, "b/g/n")
        }
        HiLinkXml.get(xml, CHANNEL)?.let { v ->
            val n = v.toIntOrNull()
            if (n != null && n > 0) out += WifiChange(CHANNEL, v, "0")   // 0 = otomatis
        }
        return out
    }

    /** Badan POST: jawaban GET dengan perubahan, ditambah penanda restart Wi-Fi yang dikirim UI resmi. */
    fun body(xml: String, changes: List<WifiChange>): String {
        var s = xml
        for (c in changes) s = HiLinkXml.set(s, c.tag, c.to)
        s = if (HiLinkXml.has(s, RESTART)) HiLinkXml.set(s, RESTART, "1")
        else s.replace(Regex("</response>\\s*$", RegexOption.IGNORE_CASE), "<$RESTART>1</$RESTART></response>")
        return HiLinkXml.toRequest(s)
    }

    /** Ringkasan satu baris untuk panel: mode, kanal, daya, lebar pita bila ada. */
    fun summary(xml: String): String {
        val parts = mutableListOf<String>()
        HiLinkXml.get(xml, MODE)?.takeIf { it.isNotEmpty() }?.let { parts += it }
        HiLinkXml.get(xml, CHANNEL)?.let { parts += if (it == "0") "Kanal otomatis" else "Kanal $it" }
        HiLinkXml.get(xml, TX_POWER)?.takeIf { it.isNotEmpty() }?.let { parts += "Daya $it%" }
        (HiLinkXml.get(xml, "WifiBandwidth") ?: HiLinkXml.get(xml, "wifibandwidth"))
            ?.takeIf { it.isNotEmpty() }?.let { parts += "Lebar $it" }
        return if (parts.isEmpty()) "—" else parts.joinToString(" · ")
    }

    fun describe(changes: List<WifiChange>): String = changes.joinToString("; ") {
        when (it.tag) {
            TX_POWER -> "daya ${it.from}% → ${it.to}%"
            MODE -> "mode ${it.from} → ${it.to}"
            CHANNEL -> "kanal ${it.from} → otomatis"
            else -> "${it.tag} ${it.from} → ${it.to}"
        }
    }
}

/** Mode jaringan seluler router (kode HiLink). */
internal object NetMode {
    const val AUTO = "00"
    const val LTE_ONLY = "03"

    fun label(code: String?): String = when (code) {
        null, "" -> "—"
        "00" -> "Otomatis"
        "01" -> "2G saja"
        "02" -> "3G saja"
        "03" -> "4G saja"
        "0302", "0203" -> "4G + 3G"
        else -> "Kode $code"
    }
}

/** Cadangan nilai asli di AiPrefs. Teks biasa per baris ("w:Kolom=nilai", "n:kode") agar bisa diuji di JVM tanpa org.json. */
internal object RouterBackup {
    fun encode(wifi: Map<String, String>, netMode: String?): String {
        val lines = wifi.entries.filter { it.key.isNotBlank() && '=' !in it.key && '\n' !in it.value }
            .map { "w:${it.key}=${it.value}" }.toMutableList()
        if (!netMode.isNullOrEmpty() && '\n' !in netMode) lines += "n:$netMode"
        return lines.joinToString("\n")
    }

    fun wifi(text: String?): Map<String, String> {
        val m = LinkedHashMap<String, String>()
        for (l in text.orEmpty().lines()) {
            if (!l.startsWith("w:")) continue
            val i = l.indexOf('=')
            if (i > 2) m[l.substring(2, i)] = l.substring(i + 1)
        }
        return m
    }

    fun net(text: String?): String? =
        text.orEmpty().lines().firstOrNull { it.startsWith("n:") }?.substring(2)?.ifEmpty { null }

    /** Gabungkan cadangan lama dengan yang baru: nilai asli yang pertama dicatat tidak boleh tertimpa. */
    fun merge(old: String?, newWifi: Map<String, String>, newNet: String?): String {
        val oldWifi = wifi(old)
        return encode(oldWifi + newWifi.filterKeys { it !in oldWifi }, net(old) ?: newNet)
    }
}

/** Hasil satu aksi untuk ditampilkan di panel. */
internal data class RouterResult(val ok: Boolean, val text: String, val needsPassword: Boolean = false)

/** Klien HTTP HiLink. Satu objek per aksi; tidak thread-safe (dipakai dari satu thread latar). */
internal class RouterClient(
    private val ctx: Context,
    private val host: String,
    private val user: String,
    private val password: String,
) {
    private class Reply(val code: Int, val body: String)

    private var cookie: String? = null
    private val tokens = ArrayDeque<String>()
    private var loggedIn = false

    private fun wifiNetwork(): Network? {
        val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        return cm.allNetworks.firstOrNull {
            val c = cm.getNetworkCapabilities(it)
            c != null && !c.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
                (c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) || c.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET))
        }
    }

    /** Wi-Fi tidak ada = HP tidak terhubung ke router; tidak perlu mencoba. */
    fun reachableNetwork(): Boolean = wifiNetwork() != null

    private fun request(method: String, path: String, body: String? = null): Reply {
        val url = URL("http://$host$path")
        val net = wifiNetwork()
        val conn = (net?.openConnection(url, Proxy.NO_PROXY) ?: url.openConnection(Proxy.NO_PROXY)) as HttpURLConnection
        try {
            conn.requestMethod = method
            conn.connectTimeout = 4000
            conn.readTimeout = 9000
            conn.instanceFollowRedirects = false
            conn.setRequestProperty("X-Requested-With", "XMLHttpRequest")
            cookie?.let { conn.setRequestProperty("Cookie", it) }
            if (tokens.isNotEmpty()) {
                conn.setRequestProperty("__RequestVerificationToken", if (tokens.size > 1) tokens.removeFirst() else tokens.first())
            }
            if (body != null) {
                conn.doOutput = true
                conn.setRequestProperty("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8")
                conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            }
            val code = conn.responseCode
            captureSession(conn)
            val stream = if (code >= 400) conn.errorStream else conn.inputStream
            val text = stream?.use { s ->
                val buf = ByteArrayOutputStream()
                s.copyTo(buf)
                buf.toString("UTF-8")
            } ?: ""
            return Reply(code, text)
        } finally {
            conn.disconnect()
        }
    }

    private fun captureSession(conn: HttpURLConnection) {
        val one = conn.getHeaderField("__RequestVerificationTokenone")
        val two = conn.getHeaderField("__RequestVerificationTokentwo")
        val single = conn.getHeaderField("__RequestVerificationToken")
        when {
            one != null -> { tokens.clear(); tokens.add(one); if (two != null) tokens.add(two) }
            single != null -> { tokens.clear(); tokens.add(single) }
        }
        conn.headerFields?.entries?.filter { it.key.equals("Set-Cookie", ignoreCase = true) }?.forEach { e ->
            e.value.forEach { c ->
                val pair = c.substringBefore(';').trim()
                if (pair.startsWith("SessionID", ignoreCase = true) && pair.substringAfter('=', "").isNotEmpty()) cookie = pair
            }
        }
    }

    private fun startSession() {
        tokens.clear(); cookie = null
        val r = request("GET", "/api/webserver/SesTokInfo")
        val info = HiLinkXml.get(r.body, "SesInfo")
        val tok = HiLinkXml.get(r.body, "TokInfo")
        if (!info.isNullOrEmpty()) cookie = info
        if (!tok.isNullOrEmpty()) tokens.add(tok)
        if (tokens.isEmpty()) {
            val t = request("GET", "/api/webserver/token")
            HiLinkXml.get(t.body, "token")?.takeIf { it.isNotEmpty() }?.let { tokens.add(it) }
        }
        if (tokens.isEmpty() && cookie == null) throw RouterException("Router tidak menjawab seperti Huawei HiLink (firmware belum didukung).")
    }

    /** Login bila kata sandi diisi. Tanpa kata sandi, lanjut tanpa login (sebagian router mengizinkan). */
    private fun login() {
        if (password.isEmpty()) return
        val st = request("GET", "/api/user/state-login")
        if (HiLinkXml.get(st.body, "State") == "0") { loggedIn = true; return }
        val type = HiLinkXml.get(st.body, "password_type")?.toIntOrNull() ?: 4
        val token = tokens.firstOrNull() ?: ""
        val hashed = when (type) {
            4 -> HiLinkAuth.passwordType4(user, password, token)
            0 -> HiLinkAuth.passwordType0(password)
            else -> throw RouterException("Jenis login router ($type) belum didukung.")
        }
        val r = request("POST", "/api/user/login", HiLinkAuth.loginBody(user, hashed, if (type == 0) 0 else 4))
        val err = HiLinkXml.errorCode(r.body)
        if (err != null) throw RouterException(HiLinkError.describe(err), err)
        loggedIn = HiLinkXml.isOk(r.body)
        if (!loggedIn) throw RouterException("Login router gagal.")
    }

    private fun ensureReady() {
        if (cookie == null && tokens.isEmpty()) {
            startSession()
            login()
        }
    }

    /** Panggilan dengan satu kali login ulang bila router minta. */
    private fun call(method: String, path: String, body: String? = null): String {
        ensureReady()
        var r = request(method, path, body)
        var err = HiLinkXml.errorCode(r.body)
        if (err != null && HiLinkError.needsLogin(err) && password.isNotEmpty()) {
            startSession(); login()
            r = request(method, path, body)
            err = HiLinkXml.errorCode(r.body)
        }
        if (err != null) throw RouterException(HiLinkError.describe(err), err)
        if (r.code !in 200..299) throw RouterException("Router menjawab HTTP ${r.code}.")
        return r.body
    }

    /** Buka sesi dan login; melempar bila sandi salah. */
    fun signIn() = ensureReady()

    fun readWifi(): String = call("GET", "/api/wlan/basic-settings")

    fun readNet(): String = call("GET", "/api/net/net-mode")

    /**
     * Baca alamat API terbuka (Lapis 2 di bagian WiFi). Dipakai dengan sandi kosong, jadi tidak pernah login;
     * alamat yang butuh login melempar [RouterException] dengan kode yang dikenali [HiLinkError.needsLogin].
     */
    fun getOpen(path: String): String = call("GET", path)

    fun writeWifi(body: String) = expectOk(call("POST", "/api/wlan/basic-settings", body))
    fun writeNet(body: String) = expectOk(call("POST", "/api/net/net-mode", body))

    private fun expectOk(reply: String) {
        if (!HiLinkXml.isOk(reply)) throw RouterException("Router tidak mengonfirmasi perubahan.")
    }
}

internal class RouterException(message: String, val code: Int? = null) : Exception(message)

/** Pintu masuk untuk panel. Semua fungsi memblokir: panggil dari thread latar. */
internal object RouterWifi {
    private fun client(ctx: Context) = RouterClient(
        ctx, RouterHost.normalize(AiPrefs.routerHost(ctx)),
        AiPrefs.routerUser(ctx), AiPrefs.routerPassword(ctx),
    )

    private fun fail(e: Exception): RouterResult = RouterResult(
        false,
        when (e) {
            is RouterException -> e.message ?: "Galat router."
            is java.net.SocketTimeoutException, is java.net.ConnectException, is java.net.NoRouteToHostException ->
                "Router tidak terjangkau. Pastikan HP terhubung ke WiFi router itu."
            else -> "Tidak bisa bicara dengan router (${e.javaClass.simpleName})."
        },
        (e as? RouterException)?.code in setOf(100003, 100004, 108001, 108002, 108006),
    )

    /** Coba sandi dulu; disimpan (terenkripsi) hanya bila router menerimanya. */
    fun savePassword(ctx: Context, password: String): RouterResult = try {
        val host = RouterHost.normalize(AiPrefs.routerHost(ctx))
        val user = AiPrefs.routerUser(ctx)
        RouterClient(ctx, host, user, password).signIn()
        AiPrefs.setRouter(ctx, host, user, password)
        RouterResult(true, "Sandi disimpan.")
    } catch (e: Exception) { fail(e).copy(needsPassword = false) }   // formulir tetap terbuka untuk dicoba lagi

    fun loadTune(ctx: Context): Pair<RouterResult, List<TuneField>> = try {
        val f = Tune.fields(client(ctx).readWifi())
        RouterResult(f.isNotEmpty(), if (f.isEmpty()) "Router ini tidak membuka pengaturan WiFi." else "Pilih nilai, lalu ketuk Terapkan.") to f
    } catch (e: Exception) { fail(e) to emptyList() }

    fun applyTune(ctx: Context, picks: Map<String, String>): RouterResult = try {
        val c = client(ctx)
        val xml = c.readWifi()
        val changes = Tune.changes(xml, picks)
        if (changes.isEmpty()) RouterResult(true, "Tidak ada yang berubah.")
        else {
            AiPrefs.setRouterBackup(ctx, RouterBackup.merge(AiPrefs.routerBackup(ctx), changes.associate { it.tag to it.from }, null))
            c.writeWifi(WifiBoost.body(xml, changes))
            RouterResult(true, "Diterapkan: ${Tune.describe(changes, Tune.LABELS)}. WiFi restart sekitar 15 detik.")
        }
    } catch (e: Exception) { fail(e) }

    fun loadDevices(ctx: Context): Pair<RouterResult, List<RouterDevice>> = try {
        val c = client(ctx)
        var list: List<RouterDevice>? = null
        for (path in listOf("/api/wlan/host-list", "/api/lan/HostInfo")) {
            list = try { Tune.devices(c.getOpen(path)) } catch (e: RouterException) {
                if (e.code != null && HiLinkError.needsLogin(e.code)) throw e else null
            }
            if (list != null) break
        }
        val l = list
        if (l == null) RouterResult(false, "Router ini tidak memberi daftar perangkat.") to emptyList()
        else RouterResult(true, "${l.size} perangkat.") to l
    } catch (e: Exception) { fail(e) to emptyList() }

    data class Snapshot(val wifi: String, val net: String, val hint: String?)

    /** Baca status. Gagal membaca = [RouterResult.ok] false dengan alasan. */
    fun check(ctx: Context): Pair<RouterResult, Snapshot?> {
        val c = client(ctx)
        if (!c.reachableNetwork()) return RouterResult(false, "HP belum terhubung ke WiFi router.") to null
        return try {
            val wifiXml = c.readWifi()
            val netMode = try { HiLinkXml.get(c.readNet(), "NetworkMode") } catch (_: RouterException) { null }
            val hint = if (WifiBoost.plan(wifiXml).isEmpty()) null else "Bisa dipercepat: " + WifiBoost.describe(WifiBoost.plan(wifiXml))
            RouterResult(true, "Terhubung") to Snapshot(WifiBoost.summary(wifiXml), NetMode.label(netMode), hint)
        } catch (e: Exception) { fail(e) to null }
    }

    /** Percepat WiFi: naikkan daya, mode, dan kanal ke nilai tercepat bila perlu. */
    fun boostWifi(ctx: Context): RouterResult {
        val c = client(ctx)
        if (!c.reachableNetwork()) return RouterResult(false, "HP belum terhubung ke WiFi router.")
        return try {
            val xml = c.readWifi()
            val changes = WifiBoost.plan(xml)
            if (changes.isEmpty()) return RouterResult(true, "WiFi sudah di pengaturan tercepat (${WifiBoost.summary(xml)}).")
            AiPrefs.setRouterBackup(
                ctx,
                RouterBackup.merge(AiPrefs.routerBackup(ctx), changes.associate { it.tag to it.from }, null),
            )
            c.writeWifi(WifiBoost.body(xml, changes))
            RouterResult(true, "Diterapkan: ${WifiBoost.describe(changes)}. WiFi restart sekitar 15 detik; sambungkan ulang bila terputus.")
        } catch (e: Exception) { fail(e) }
    }

    /** Atur mode jaringan seluler router: 4G saja atau otomatis. */
    fun setNetMode(ctx: Context, lteOnly: Boolean): RouterResult {
        val c = client(ctx)
        if (!c.reachableNetwork()) return RouterResult(false, "HP belum terhubung ke WiFi router.")
        return try {
            val xml = c.readNet()
            val cur = HiLinkXml.get(xml, "NetworkMode")
                ?: return RouterResult(false, "Router ini tidak menyediakan pengaturan mode jaringan.")
            val want = if (lteOnly) NetMode.LTE_ONLY else NetMode.AUTO
            if (cur == want) return RouterResult(true, "Mode jaringan sudah ${NetMode.label(cur)}.")
            if (lteOnly) AiPrefs.setRouterBackup(ctx, RouterBackup.merge(AiPrefs.routerBackup(ctx), emptyMap(), cur))
            c.writeNet(HiLinkXml.toRequest(HiLinkXml.set(xml, "NetworkMode", want)))
            RouterResult(true, "Mode jaringan: ${NetMode.label(cur)} → ${NetMode.label(want)}. Sinyal bisa putus beberapa detik.")
        } catch (e: Exception) { fail(e) }
    }

    /** Kembalikan semua nilai asli yang pernah dicadangkan. */
    fun restore(ctx: Context): RouterResult {
        val backup = AiPrefs.routerBackup(ctx)
        val wifi = RouterBackup.wifi(backup)
        val net = RouterBackup.net(backup)
        if (wifi.isEmpty() && net == null) return RouterResult(true, "Tidak ada perubahan yang perlu dikembalikan.")
        val c = client(ctx)
        if (!c.reachableNetwork()) return RouterResult(false, "HP belum terhubung ke WiFi router.")
        return try {
            val notes = mutableListOf<String>()
            if (wifi.isNotEmpty()) {
                val xml = c.readWifi()
                val changes = wifi.filter { (k, v) -> HiLinkXml.has(xml, k) && HiLinkXml.get(xml, k) != v }
                    .map { (k, v) -> WifiChange(k, HiLinkXml.get(xml, k) ?: "", v) }
                if (changes.isNotEmpty()) { c.writeWifi(WifiBoost.body(xml, changes)); notes += "WiFi dikembalikan" }
            }
            if (net != null) {
                val xml = c.readNet()
                if (HiLinkXml.get(xml, "NetworkMode") != net) {
                    c.writeNet(HiLinkXml.toRequest(HiLinkXml.set(xml, "NetworkMode", net)))
                    notes += "mode jaringan ${NetMode.label(net)}"
                }
            }
            AiPrefs.setRouterBackup(ctx, "")
            RouterResult(true, if (notes.isEmpty()) "Sudah sama dengan semula." else "Dikembalikan: ${notes.joinToString(", ")}.")
        } catch (e: Exception) { fail(e) }
    }
}
