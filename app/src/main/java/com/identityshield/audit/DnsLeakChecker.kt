package com.frostbyte.identityshield.audit

import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress

/**
 * Performs a real hostname lookup through Android's configured system resolver.
 * This shows whether that lookup returned records; OS resolver caching may apply. It
 * cannot identify the resolver or prove that DNS queries are private or leak-free.
 */
object DnsLeakChecker {
    private const val TEST_HOST = "example.com"

    fun check(onResult: (String) -> Unit) {
        Thread {
            val start = System.nanoTime()
            val result = try {
                val addresses = InetAddress.getAllByName(TEST_HOST)
                val elapsedMs = (System.nanoTime() - start) / 1_000_000
                if (addresses.isEmpty()) {
                    "DNS gagal: resolver sistem tidak mengembalikan alamat untuk $TEST_HOST."
                } else {
                    val summary = addresses.take(4).joinToString { address ->
                        when (address) {
                            is Inet4Address -> "IPv4 ${address.hostAddress}"
                            is Inet6Address -> "IPv6 ${address.hostAddress}"
                            else -> address.hostAddress
                        }
                    }
                    "Lookup DNS berhasil ($elapsedMs ms): $summary. Resolver yang dipakai mengikuti konfigurasi Android/jaringan. Ini bukan tes DNS leak dan tidak mengidentifikasi operator resolver."
                }
            } catch (e: Exception) {
                "Lookup DNS gagal: ${(e.message ?: e.javaClass.simpleName).take(100)}. Penyebab bisa berupa jaringan, DNS, atau host uji."
            }
            onResult(result)
        }.start()
    }
}
