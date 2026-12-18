package com.frostbyte.wrt.vpn

/**
 * Pengurai/penyusun paket IPv4+UDP minimal untuk pengalih DNS VPN lokal.
 * Murni (tanpa Android API) supaya mudah diuji.
 */
object DnsPacket {
    class Query(
        val srcAddr: ByteArray, // 4 byte, alamat IPv4 pengirim
        val srcPort: Int,
        val dnsPayload: ByteArray
    )

    private fun u8(b: ByteArray, i: Int): Int = b[i].toInt() and 0xFF
    private fun u16(b: ByteArray, i: Int): Int = (u8(b, i) shl 8) or u8(b, i + 1)

    private fun put16(b: ByteArray, i: Int, v: Int) {
        b[i] = ((v shr 8) and 0xFF).toByte()
        b[i + 1] = (v and 0xFF).toByte()
    }

    /** Hanya UDP IPv4 menuju [fakeDns]:53 yang tidak terfragmentasi; selain itu null. */
    fun parse(buf: ByteArray, len: Int, fakeDns: ByteArray): Query? {
        if (len < 28) return null
        if (((u8(buf, 0) shr 4) and 0xF) != 4) return null
        val ihl = (u8(buf, 0) and 0xF) * 4
        if (ihl < 20 || len < ihl + 8) return null
        if (u8(buf, 9) != 17) return null
        // Tolak fragmen (offset != 0 atau flag MF).
        if ((u16(buf, 6) and 0x3FFF) != 0) return null
        for (i in 0 until 4) {
            if (buf[16 + i] != fakeDns[i]) return null
        }
        if (u16(buf, ihl + 2) != 53) return null
        val udpLen = u16(buf, ihl + 4)
        if (udpLen < 8 || ihl + udpLen > len) return null
        return Query(
            srcAddr = buf.copyOfRange(12, 16),
            srcPort = u16(buf, ihl),
            dnsPayload = buf.copyOfRange(ihl + 8, ihl + udpLen)
        )
    }

    fun checksum(b: ByteArray, off: Int, len: Int): Int {
        var sum = 0
        var i = off
        while (i + 1 < off + len) {
            sum += u16(b, i)
            i += 2
        }
        while ((sum shr 16) != 0) {
            sum = (sum and 0xFFFF) + (sum shr 16)
        }
        return sum.inv() and 0xFFFF
    }

    /** Paket balasan: dari [fakeDns]:53 ke pengirim asli, isi = jawaban DNS. */
    fun buildResponse(q: Query, fakeDns: ByteArray, dns: ByteArray, dnsLen: Int): ByteArray {
        val total = 20 + 8 + dnsLen
        val p = ByteArray(total)
        p[0] = 0x45
        put16(p, 2, total)
        put16(p, 6, 0x4000) // Don't Fragment
        p[8] = 64
        p[9] = 17
        System.arraycopy(fakeDns, 0, p, 12, 4)
        System.arraycopy(q.srcAddr, 0, p, 16, 4)
        put16(p, 10, checksum(p, 0, 20))
        put16(p, 20, 53)
        put16(p, 22, q.srcPort)
        put16(p, 24, 8 + dnsLen)
        // Checksum UDP 0 = tidak dipakai (sah untuk IPv4).
        System.arraycopy(dns, 0, p, 28, dnsLen)
        return p
    }
}
