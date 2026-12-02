package com.frostbyte.identityshield.audit

import java.net.HttpURLConnection
import java.net.URL

/** Direct network IP check. It is intentionally not routed through the WebView proxy. */
object IpChecker {
    fun fetch(onResult: (String) -> Unit) {
        Thread {
            val result = try {
                val connection = URL("https://api.ipify.org?format=text").openConnection() as HttpURLConnection
                connection.connectTimeout = 8000
                connection.readTimeout = 8000
                connection.instanceFollowRedirects = false
                connection.useCaches = false
                connection.setRequestProperty("Accept", "text/plain")
                try {
                    val code = connection.responseCode
                    if (code !in 200..299) "Cek IP gagal: HTTP $code"
                    else {
                        val ip = connection.inputStream.bufferedReader().use { reader -> IpAddressValidator.readAndNormalize(reader) }
                        if (ip == null) "Balasan layanan cek IP tidak valid." else ip
                    }
                } finally {
                    connection.disconnect()
                }
            } catch (e: Exception) {
                "Cek IP gagal: ${(e.message ?: e.javaClass.simpleName).take(120)}"
            }
            onResult(result)
        }.start()
    }
}
