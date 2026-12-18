package com.frostbyte.wrt.overlay

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.Proxy
import java.net.URL
import kotlin.math.roundToInt

/*
 * QoS router.
 *  - OpenWrt: SQM (cake) lewat ubus JSON-RPC (/ubus). Butuh paket sqm-scripts di router.
 *  - Huawei HiLink: hanya pemeriksaan baca-saja. Firmware HiLink tidak seragam, jadi tidak ada penulisan tebakan.
 */

/** Hitungan murni (mudah diuji): kecepatan Mbps dari pengguna -> nilai SQM. */
internal object QosPlan {
    const val MAX_MBPS = 10_000.0
    /** SQM sebaiknya sedikit di bawah kecepatan nyata agar antrean ada di router, bukan di ISP. */
    const val HEADROOM = 0.9

    fun parseMbps(text: String): Double? =
        text.trim().replace(',', '.').toDoubleOrNull()?.takeIf { it > 0.0 && it <= MAX_MBPS }

    fun shapedKbps(mbps: Double): Int = (mbps * 1000.0 * HEADROOM).roundToInt().coerceAtLeast(1)

    /** Nama perangkat jaringan yang aman untuk dimasukkan ke UCI (eth1, wwan0, br-lan, ...). */
    fun validIface(name: String): Boolean = Regex("[A-Za-z0-9_.@-]{1,32}").matches(name)

    fun sqmValues(iface: String, downMbps: Double, upMbps: Double): Map<String, String> = mapOf(
        "enabled" to "1",
        "interface" to iface,
        "download" to shapedKbps(downMbps).toString(),
        "upload" to shapedKbps(upMbps).toString(),
        "qdisc" to "cake",
        "script" to "piece_of_cake.qos",
        "linklayer" to "none",
    )
}

internal class UbusStatus(val status: Int) : Exception("ubus status $status") {
    fun describe(): String = when (status) {
        2 -> "Router menolak perintah (argumen tidak valid)."
        3 -> "Fitur ini tidak ada di router (paket belum terpasang)."
        4 -> "Data tidak ditemukan. Pasang paket sqm-scripts di router."
        6 -> "Akses ditolak. Akun ini tidak punya izin untuk perintah itu."
        else -> "Router menolak perintah (kode $status)."
    }
}

/** Klien ubus lewat HTTP (uhttpd-mod-ubus). Satu objek per aksi; dipakai dari satu thread latar. */
internal class UbusClient(private val ctx: Context, private val host: String) {
    private var sid = NULL_SID

    private fun wifiNetwork(): Network? {
        val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        return cm.allNetworks.firstOrNull {
            val c = cm.getNetworkCapabilities(it)
            c != null && !c.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
                (c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) || c.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET))
        }
    }

    private fun post(params: JSONArray): JSONObject {
        val url = URL("http://$host/ubus")
        val net = wifiNetwork()
        val conn = (net?.openConnection(url, Proxy.NO_PROXY) ?: url.openConnection(Proxy.NO_PROXY)) as HttpURLConnection
        try {
            conn.requestMethod = "POST"
            conn.connectTimeout = 4000
            conn.readTimeout = 9000
            conn.instanceFollowRedirects = false
            conn.doOutput = true
            conn.setRequestProperty("Content-Type", "application/json")
            val body = JSONObject().put("jsonrpc", "2.0").put("id", 1).put("method", "call").put("params", params).toString()
            conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            val code = conn.responseCode
            if (code !in 200..299) throw RouterException("Router menjawab HTTP $code. Ini bukan OpenWrt, atau ubus HTTP mati.")
            val text = conn.inputStream.use { it.readBytes().toString(Charsets.UTF_8) }
            return try { JSONObject(text) } catch (_: JSONException) {
                throw RouterException("Router tidak menjawab seperti OpenWrt.")
            }
        } finally {
            conn.disconnect()
        }
    }

    /** Hasil data ubus (objek kedua dari [status, data]); status bukan 0 dilempar sebagai [UbusStatus]. */
    fun call(obj: String, method: String, args: JSONObject = JSONObject()): JSONObject {
        val reply = post(JSONArray().put(sid).put(obj).put(method).put(args))
        reply.optJSONObject("error")?.let { throw RouterException("Router: ${it.optString("message", "galat")}") }
        val res = reply.optJSONArray("result") ?: throw RouterException("Jawaban router tidak dikenal.")
        val status = res.optInt(0, -1)
        if (status != 0) throw UbusStatus(status)
        return res.optJSONObject(1) ?: JSONObject()
    }

    fun login(user: String, password: String) {
        sid = NULL_SID
        val data = try {
            call("session", "login", JSONObject().put("username", user).put("password", password))
        } catch (e: UbusStatus) {
            throw RouterException("Login router ditolak. Periksa nama pengguna dan kata sandi.")
        }
        val token = data.optString("ubus_rpc_session", "")
        if (token.isEmpty()) throw RouterException("Login router gagal.")
        sid = token
    }

    companion object { private const val NULL_SID = "00000000000000000000000000000000" }
}

internal object RouterQos {
    private const val CONFIG = "sqm"
    private const val SECTION = "wrt_qos"

    private fun host(ctx: Context) = RouterHost.normalize(AiPrefs.routerHost(ctx))

    private fun fail(e: Exception): RouterResult = RouterResult(
        false,
        when (e) {
            is RouterException -> e.message ?: "Galat router."
            is UbusStatus -> e.describe()
            is java.net.SocketTimeoutException, is java.net.ConnectException, is java.net.NoRouteToHostException ->
                "Router tidak terjangkau. Pastikan HP terhubung ke WiFi router itu."
            else -> "Tidak bisa bicara dengan router (${e.javaClass.simpleName})."
        },
    )

    /** Coba akun yang tersimpan; OpenWrt biasanya memakai "root", bukan "admin". */
    private fun openClient(ctx: Context, password: String): UbusClient {
        val h = host(ctx)
        val first = AiPrefs.routerUser(ctx)
        val users = if (first == "root") listOf("root") else listOf(first, "root")
        var last: RouterException? = null
        for (u in users) {
            val c = UbusClient(ctx, h)
            try { c.login(u, password); return c } catch (e: RouterException) { last = e }
        }
        throw last ?: RouterException("Login router gagal.")
    }

    /** Uji sandi lewat ubus; disimpan (terenkripsi) hanya bila diterima. */
    fun savePassword(ctx: Context, password: String): RouterResult = try {
        openClient(ctx, password)
        AiPrefs.setRouter(ctx, host(ctx), AiPrefs.routerUser(ctx), password)
        RouterResult(true, "Sandi disimpan.")
    } catch (e: Exception) { fail(e) }

    private fun needPassword(ctx: Context): RouterResult? =
        if (AiPrefs.hasRouterPassword(ctx)) null else RouterResult(false, "Isi kata sandi router dahulu.", needsPassword = true)

    /** Perangkat WAN (mis. eth1, wwan0) dari antarmuka logis "wan". */
    private fun wanDevice(c: UbusClient): String? = try {
        c.call("network.interface.wan", "status").optString("l3_device", "").takeIf { QosPlan.validIface(it) }
    } catch (_: Exception) { null }

    private fun queueSection(values: JSONObject): String? {
        val keys = values.keys()
        while (keys.hasNext()) {
            val k = keys.next()
            if (values.optJSONObject(k)?.optString(".type") == "queue") return k
        }
        return null
    }

    /** Status SQM bila router OpenWrt; selain itu pemeriksaan HiLink baca-saja. */
    fun check(ctx: Context): RouterResult {
        needPassword(ctx)?.let { return it }
        val pw = AiPrefs.routerPassword(ctx)
        return try {
            val c = openClient(ctx, pw)
            val values = try { c.call("uci", "get", JSONObject().put("config", CONFIG)).optJSONObject("values") }
            catch (e: UbusStatus) { if (e.status == 4) null else throw e }
            if (values == null) return RouterResult(true, "OpenWrt terdeteksi. SQM belum terpasang (pasang paket sqm-scripts).")
            val sec = queueSection(values)?.let { values.optJSONObject(it) }
            if (sec == null) RouterResult(true, "OpenWrt terdeteksi. SQM terpasang, belum ada antrean.")
            else {
                val on = sec.optString("enabled") == "1"
                RouterResult(true, if (on) "SQM aktif di ${sec.optString("interface")}: turun ${sec.optString("download")} / naik ${sec.optString("upload")} kbit/s."
                else "SQM terpasang tetapi mati.")
            }
        } catch (e: RouterException) {
            // Bukan OpenWrt: coba Huawei HiLink.
            if (e.message?.contains("OpenWrt") == true || e.message?.startsWith("Router menjawab HTTP") == true) probeHiLink(ctx) else fail(e)
        } catch (e: Exception) { fail(e) }
    }

    /** Baca-saja: laporkan endpoint HiLink yang menjawab. Tidak menulis apa pun. */
    private fun probeHiLink(ctx: Context): RouterResult = try {
        val c = RouterClient(ctx, host(ctx), AiPrefs.routerUser(ctx), AiPrefs.routerPassword(ctx))
        val known = listOf(
            "/api/wlan/host-list" to "daftar perangkat",
            "/api/monitoring/traffic-statistics" to "statistik lalu lintas",
        )
        val qosGuess = listOf("/api/ntwk/qos", "/api/net/qos", "/api/wlan/qos")
        fun ok(path: String) = try { c.getOpen(path).isNotBlank() } catch (e: RouterException) { false }
        val have = known.filter { ok(it.first) }.map { it.second }
        val qos = qosGuess.firstOrNull { ok(it) }
        val text = buildString {
            append("Router Huawei HiLink. ")
            append(if (have.isEmpty()) "Tidak ada data lalu lintas yang bisa dibaca. " else "Bisa dibaca: ${have.joinToString(", ")}. ")
            append(if (qos != null) "Endpoint QoS ditemukan ($qos), belum dipakai karena formatnya beda tiap firmware."
            else "Tidak ada endpoint QoS yang dikenal; batas kecepatan per perangkat harus diatur lewat halaman web router.")
        }
        RouterResult(true, text)
    } catch (e: Exception) { fail(e) }

    fun apply(ctx: Context, downMbps: Double, upMbps: Double): RouterResult {
        needPassword(ctx)?.let { return it }
        return try {
            val c = openClient(ctx, AiPrefs.routerPassword(ctx))
            val current = try { c.call("uci", "get", JSONObject().put("config", CONFIG)).optJSONObject("values") }
            catch (e: UbusStatus) { if (e.status == 4) return RouterResult(false, "SQM belum terpasang. Pasang paket sqm-scripts di router dahulu.") else throw e }
            val existing = current?.let { queueSection(it) }
            val iface = existing?.let { current.optJSONObject(it)?.optString("interface")?.takeIf { n -> QosPlan.validIface(n) } }
                ?: wanDevice(c)
                ?: return RouterResult(false, "Antarmuka WAN tidak ditemukan. Atur SQM sekali lewat LuCI, lalu coba lagi.")
            val values = JSONObject(QosPlan.sqmValues(iface, downMbps, upMbps))
            val section = existing ?: run {
                c.call("uci", "add", JSONObject().put("config", CONFIG).put("type", "queue").put("name", SECTION))
                SECTION
            }
            c.call("uci", "set", JSONObject().put("config", CONFIG).put("section", section).put("values", values))
            c.call("uci", "commit", JSONObject().put("config", CONFIG))
            restart(c)
            RouterResult(true, "SQM aktif di $iface: turun ${QosPlan.shapedKbps(downMbps)} / naik ${QosPlan.shapedKbps(upMbps)} kbit/s.")
        } catch (e: Exception) { fail(e) }
    }

    fun disable(ctx: Context): RouterResult {
        needPassword(ctx)?.let { return it }
        return try {
            val c = openClient(ctx, AiPrefs.routerPassword(ctx))
            val values = try { c.call("uci", "get", JSONObject().put("config", CONFIG)).optJSONObject("values") }
            catch (e: UbusStatus) { if (e.status == 4) null else throw e }
            val section = values?.let { queueSection(it) } ?: return RouterResult(true, "SQM sudah tidak aktif.")
            c.call("uci", "set", JSONObject().put("config", CONFIG).put("section", section)
                .put("values", JSONObject().put("enabled", "0")))
            c.call("uci", "commit", JSONObject().put("config", CONFIG))
            restart(c)
            RouterResult(true, "SQM dimatikan.")
        } catch (e: Exception) { fail(e) }
    }

    /** Muat ulang SQM. Bila akun tidak boleh menjalankan perintah, pengaturan tetap tersimpan. */
    private fun restart(c: UbusClient) {
        try {
            c.call("file", "exec", JSONObject().put("command", "/etc/init.d/sqm").put("params", JSONArray().put("restart")))
        } catch (_: UbusStatus) {
            throw RouterException("Pengaturan tersimpan, tetapi SQM belum dimuat ulang. Jalankan /etc/init.d/sqm restart di router.")
        }
    }
}
