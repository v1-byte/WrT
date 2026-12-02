package com.frostbyte.identityshield.audit

import java.net.InetSocketAddress
import java.net.Proxy
import java.net.URL
import java.net.HttpURLConnection

/** Checks the public IP through the supplied HTTP proxy endpoint (host:port). */
object ProxyAudit {
    fun fetchPublicIp(endpoint: String, onResult: (String) -> Unit) {
        Thread {
            val result = try {
                val parsed = ProxyEndpoint.parse(endpoint)
                    ?: throw IllegalArgumentException("Format harus host:port atau [IPv6]:port")
                val proxy = Proxy(Proxy.Type.HTTP, InetSocketAddress(parsed.host, parsed.port))
                val connection = (URL("https://api.ipify.org?format=text").openConnection(proxy) as HttpURLConnection)
                connection.connectTimeout = 8000
                connection.readTimeout = 8000
                connection.instanceFollowRedirects = false
                connection.useCaches = false
                connection.setRequestProperty("Accept", "text/plain")
                try {
                    val code = connection.responseCode
                    if (code !in 200..299) "Gagal melalui proxy: HTTP $code"
                    else {
                        val ip = connection.inputStream.bufferedReader().use { reader -> IpAddressValidator.readAndNormalize(reader) }
                        if (ip == null) "Balasan tes proxy bukan alamat IP yang valid."
                        else "IP keluar via proxy: $ip"
                    }
                } finally {
                    connection.disconnect()
                }
            } catch (e: Exception) {
                "Tes proxy gagal: ${(e.message ?: e.javaClass.simpleName).take(120)}"
            }
            onResult(result)
        }.start()
    }

}
