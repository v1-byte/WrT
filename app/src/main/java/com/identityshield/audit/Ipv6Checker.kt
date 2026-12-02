package com.frostbyte.identityshield.audit

import java.net.HttpURLConnection
import java.net.Inet6Address
import java.net.Proxy
import java.net.URL

/**
 * Tests an HTTPS request to an IPv6-only public IP-echo endpoint. A returned IPv6
 * address demonstrates reachability for this app request to this endpoint only.
 */
object Ipv6Checker {
    private const val TEST_HOST = "api6.ipify.org"
    private const val TEST_URL = "https://api6.ipify.org?format=text"

    fun check(onResult: (String) -> Unit) {
        Thread {
            val result = try {
                val resolved = java.net.InetAddress.getAllByName(TEST_HOST)
                if (resolved.none { it is Inet6Address }) {
                    "IPv6 belum teruji: $TEST_HOST tidak mengembalikan alamat IPv6 melalui resolver sistem."
                } else {
                    val connection = URL(TEST_URL).openConnection(Proxy.NO_PROXY) as HttpURLConnection
                    connection.connectTimeout = 8000
                    connection.readTimeout = 8000
                    connection.instanceFollowRedirects = false
                    connection.useCaches = false
                    connection.setRequestProperty("Accept", "text/plain")
                    try {
                        val code = connection.responseCode
                        if (code !in 200..299) {
                            "Tes koneksi IPv6 gagal: endpoint mengembalikan HTTP $code."
                        } else {
                            val address = connection.inputStream.bufferedReader().use { IpAddressValidator.readAndNormalize(it) }
                            if (address == null || !address.contains(':')) {
                                "Tes IPv6 tidak terkonfirmasi: respons endpoint bukan alamat IPv6 yang valid."
                            } else {
                                "Koneksi HTTPS ke endpoint IPv6 berhasil; alamat keluar teramati: $address. Hanya request aplikasi ini ke $TEST_HOST yang diuji—bukan semua trafik, WebView, proxy, atau aplikasi lain. Endpoint menerima alamat jaringan publik."
                            }
                        }
                    } finally {
                        connection.disconnect()
                    }
                }
            } catch (e: Exception) {
                "Tes IPv6 gagal atau tidak tersedia: ${(e.message ?: e.javaClass.simpleName).take(100)}. Ini tidak membuktikan IPv6 mati untuk semua jaringan/tujuan."
            }
            onResult(result)
        }.start()
    }
}
