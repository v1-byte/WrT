package com.frostbyte.wrt.overlay

/**
 * Penyamar teks yang MURNI (tanpa Android). Dipakai sebelum apa pun disimpan ke ingatan
 * ([ChatMemory], [AgentMemory], [AgentCheckpoint]) supaya kata sandi, kunci API, token, nomor kartu,
 * dan kode OTP tidak ikut tersimpan di perangkat atau terkirim lagi ke penyedia AI sebagai "ingatan".
 *
 * Sengaja konservatif: lebih baik menyamarkan sedikit berlebihan daripada membiarkan rahasia lolos.
 * Ini BUKAN penyaring untuk teks layar yang dikirim ke penyedia (itu urusan terpisah).
 */
object MemoryScrub {
    private val JWT = Regex("""eyJ[\w-]{8,}\.[\w-]{8,}\.[\w-]{6,}""")
    private val BEARER = Regex("""(?i)\b(bearer|basic)\s+[A-Za-z0-9._~+/=-]{12,}""")
    private val API_KEY = Regex(
        """\b(sk-[A-Za-z0-9_-]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|AIza[0-9A-Za-z_-]{20,}|AKIA[0-9A-Z]{12,}|""" +
            """xox[abprs]-[A-Za-z0-9-]{10,}|gsk_[A-Za-z0-9]{20,}|nvapi-[A-Za-z0-9_-]{20,})"""
    )
    // 13-19 digit, boleh dipisah spasi/strip, diakhiri digit (tanpa memakan spasi di belakangnya).
    private val CARD = Regex("""\b\d(?:[ -]?\d){12,18}\b""")

    // Kata pemicu (OTP, PIN, CVV, sandi) lalu angka 4-8 digit tak lama sesudahnya.
    private val CODE = Regex(
        """(?i)\b(otp|pin|cvv|cvc|kode verifikasi|kode otp|kode keamanan|verification code|password|kata sandi)\b""" +
            """([^\n\d]{0,24})(\d{4,8})\b"""
    )

    const val MARK = "[disamarkan]"

    fun scrub(text: String): String {
        if (text.isEmpty()) return text
        var s = text
        s = JWT.replace(s, "[disamarkan:jwt]")
        s = BEARER.replace(s) { m -> m.groupValues[1] + " " + MARK }
        s = API_KEY.replace(s, "[disamarkan:kunci]")
        s = CARD.replace(s) { m ->
            if (luhn(m.value.filter { it.isDigit() })) "[disamarkan:kartu]" else m.value
        }
        s = CODE.replace(s) { m -> m.groupValues[1] + m.groupValues[2] + MARK }
        return s
    }

    /** Cek Luhn untuk nomor kartu: 13..19 digit. */
    internal fun luhn(digits: String): Boolean {
        if (digits.length !in 13..19) return false
        var sum = 0
        var alt = false
        for (i in digits.length - 1 downTo 0) {
            var n = digits[i] - '0'
            if (alt) {
                n *= 2
                if (n > 9) n -= 9
            }
            sum += n
            alt = !alt
        }
        return sum % 10 == 0
    }
}
