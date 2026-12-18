package com.frostbyte.wrt.overlay

/**
 * Penyaring teks LAYAR sebelum dikirim ke penyedia AI (poin 9), bagian MURNI (tanpa Android).
 *
 * Beda dengan [MemoryScrub] (untuk yang DISIMPAN): ini untuk apa yang DIKIRIM. Karena agen perlu
 * membaca layar untuk bekerja, penyaring ini menyamarkan nilai rahasia yang tampak di teks layar
 * (OTP, nomor kartu, token, kunci API, CVV, PIN, nomor rekening/IBAN, kode pemulihan, parameter rahasia di URL), tetapi
 * tidak menghapus label tombol dan teks biasa supaya agen tetap bisa bekerja.
 *
 * Sengaja konservatif: lebih baik menyamarkan sedikit berlebihan daripada membiarkan rahasia lolos.
 * Nomor elemen "[n]" yang dipakai agen tidak disentuh (penyaring dipanggil pada isi baris, bukan nomor).
 */
object ScreenRedactor {
    const val OTP = "[OTP disamarkan]"
    const val CARD = "[kartu disamarkan]"
    const val TOKEN = "[token disamarkan]"
    const val SECRET = "[disamarkan]"

    private val JWT = Regex("""eyJ[\w-]{8,}\.[\w-]{8,}\.[\w-]{6,}""")
    private val BEARER = Regex("""(?i)\b(bearer|basic)\s+[A-Za-z0-9._~+/=-]{12,}""")
    private val VENDOR_KEY = Regex(
        """\b(sk-[A-Za-z0-9_-]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AIza[0-9A-Za-z_-]{20,}|""" +
            """AKIA[0-9A-Z]{12,}|xox[abprs]-[A-Za-z0-9-]{10,}|gsk_[A-Za-z0-9]{20,}|nvapi-[A-Za-z0-9_-]{20,}|""" +
            """pk_(live|test)_[A-Za-z0-9]{16,}|sk_(live|test)_[A-Za-z0-9]{16,})"""
    )

    // Nomor kartu: 13..19 digit, boleh dipisah spasi/strip, lolos Luhn.
    private val CARD_NUM = Regex("""(?<![\d])\d(?:[ -]?\d){12,18}(?![\d])""")

    // Kata pemicu lalu kode 4..10 karakter angka (atau 6-8 huruf-angka untuk kode pemulihan) di dekatnya.
    private val TRIGGER_WORDS =
        """otp|one[- ]?time (?:password|code|pin)|pin|cvv|cvc|cvn|kode verifikasi|kode otp|kode keamanan|kode rahasia|""" +
            """kode sekali pakai|verification code|security code|auth(?:entication)? code|passcode|kode akses|""" +
            """token|2fa|mfa|tac|kata sandi|sandi|password|passwd"""
    private val CODE_AFTER = Regex(
        """(?i)\b($TRIGGER_WORDS)\b([^\n\d]{0,30}?)(\d(?:[ -]?\d){3,9})\b"""
    )
    // CVV/CVC biasanya 3 digit (4 untuk Amex).
    private val CVV = Regex("""(?i)\b(cvv2?|cvc2?|cvn|kode cvv)\b([^\n\d]{0,20}?)(\d{3,4})\b""")
    private val CODE_BEFORE = Regex(
        """(?i)\b(\d{4,8})\b(?=[^\n\d]{0,20}\b(?:adalah|is)\b[^\n]{0,20}\b(?:kode|code|otp|pin)\b)"""
    )

    // "kode ... 123456" tanpa kata pemicu eksplisit tetapi ada kata "jangan bagikan" dll. dalam baris yang sama.
    private val DONT_SHARE = Regex("""(?i)(jangan (?:bagikan|beritahukan|berikan)|do not share|don't share|rahasia)""")
    private val LONE_CODE = Regex("""\b\d{4,8}\b""")

    // Kata pemicu lalu string rahasia (bukan angka murni): kunci, token, secret, kode pemulihan.
    private val SECRET_AFTER = Regex(
        """(?i)\b(api[ _-]?key|secret(?: key)?|access[ _-]?token|refresh[ _-]?token|private[ _-]?key|seed phrase|""" +
            """recovery (?:code|key)|kode pemulihan|kunci (?:rahasia|pribadi|api)|token akses)\b""" +
            """([\s:=\-"']{1,6})([A-Za-z0-9_\-+/=.]{8,})"""
    )

    // Nomor rekening/IBAN/kartu bertanda.
    private val IBAN = Regex("""\b[A-Z]{2}\d{2}[ ]?(?:[A-Z0-9]{4}[ ]?){3,7}[A-Z0-9]{1,4}\b""")
    private val ACCOUNT = Regex(
        """(?i)\b(no(?:mor)?\.?\s*(?:rek(?:ening)?|akun|kartu)|account (?:number|no\.?)|acct(?:\.|\s*no\.?)?|rekening)\b""" +
            """([^\n\d]{0,16})(\d(?:[ -]?\d){7,18})"""
    )

    // Panjang acak mirip token (huruf+angka campur, tanpa spasi, >= 32) yang bukan URL/hash polos.
    private val LONG_RANDOM = Regex("""\b(?=[A-Za-z0-9_-]*\d)(?=[A-Za-z0-9_-]*[A-Za-z])[A-Za-z0-9_-]{32,}\b""")
    private val HEX_HASH = Regex("""^[0-9a-fA-F]{32,}$""")
    private val UUID = Regex("""[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}""")

    // Kata sandi/token dalam parameter URL.
    private val URL_SECRET_PARAM = Regex(
        """(?i)([?&;#](?:access_token|id_token|refresh_token|token|auth|key|api_key|apikey|secret|password|passwd|pwd|code|otp|sig|signature|session|sessionid|sid|jwt|bearer)=)[^&#\s"']+"""
    )

    /** Hitung berapa kali sesuatu disamarkan: untuk pencatatan ("n nilai disamarkan"), tanpa isi. */
    data class Result(val text: String, val hits: Int)

    fun redact(text: String): String = redactCounted(text).text

    fun redactCounted(text: String): Result {
        if (text.isEmpty()) return Result(text, 0)
        var n = 0
        var s = text

        fun sub(re: Regex, f: (MatchResult) -> String?): Unit {
            s = re.replace(s) { m ->
                val r = f(m)
                if (r == null) m.value else { n++; r }
            }
        }

        sub(JWT) { TOKEN }
        sub(BEARER) { m -> m.groupValues[1] + " " + SECRET }
        sub(VENDOR_KEY) { TOKEN }
        sub(URL_SECRET_PARAM) { m -> m.groupValues[1] + SECRET }
        sub(SECRET_AFTER) { m -> m.groupValues[1] + m.groupValues[2] + SECRET }
        sub(CARD_NUM) { m ->
            val d = m.value.filter { it.isDigit() }
            if (luhn(d)) CARD else null
        }
        sub(ACCOUNT) { m -> m.groupValues[1] + m.groupValues[2] + SECRET }
        sub(IBAN) { m -> if (ibanOk(m.value)) SECRET else null }
        sub(CVV) { m -> m.groupValues[1] + m.groupValues[2] + OTP }
        sub(CODE_AFTER) { m -> m.groupValues[1] + m.groupValues[2] + OTP }
        sub(CODE_BEFORE) { OTP }
        sub(LONG_RANDOM) { m ->
            val v = m.value
            if (HEX_HASH.matches(v) || UUID.matches(v)) null else TOKEN
        }

        // Baris yang berpesan "jangan bagikan" hampir pasti memuat kode sekali pakai.
        if (DONT_SHARE.containsMatchIn(s) && LONE_CODE.containsMatchIn(s)) {
            s = s.lines().joinToString("\n") { line ->
                if (DONT_SHARE.containsMatchIn(line) && LONE_CODE.containsMatchIn(line)) {
                    n++
                    LONE_CODE.replace(line, OTP)
                } else line
            }
        }
        return Result(s, n)
    }

    /**
     * Saring satu baris layar berformat "[n] tombol "…"" atau "teks: …" tanpa merusak nomor elemen.
     * Hanya isi yang disamarkan; awalan "[n] " dipertahankan persis.
     */
    fun redactLine(line: String): String {
        val m = NUMBERED.find(line) ?: return redact(line)
        return m.value + redact(line.substring(m.value.length))
    }

    private val NUMBERED = Regex("""^\[\d+]\s""")

    private val PREFIX = Regex("""^(?:\[\d+]\s+|teks:\s*)""")
    private val TRIGGER_ONLY = Regex("""(?i)\b($TRIGGER_WORDS)\b[^\n\d]{0,24}$""")
    private val BARE_CODE = Regex("""^\d(?:[ -]?\d){3,9}$""")

    /**
     * Saring seluruh teks layar (banyak baris). Selain per baris, menangkap pola OTP yang tampil di
     * node terpisah: baris berisi kata pemicu saja ("Kode OTP") diikuti baris berisi angka saja.
     * Nomor elemen "[n]" dan awalan "teks:" dipertahankan.
     */
    fun redactScreen(text: String): String {
        if (text.isEmpty()) return text
        val lines = text.split('\n')
        val out = ArrayList<String>(lines.size)
        var prevTrigger = false
        for (line in lines) {
            val pre = PREFIX.find(line)?.value ?: ""
            val body = line.substring(pre.length)
            val cleaned = if (prevTrigger && BARE_CODE.matches(body.trim())) OTP else redact(body)
            out.add(pre + cleaned)
            prevTrigger = body.length <= 48 && TRIGGER_ONLY.containsMatchIn(body)
        }
        return out.joinToString("\n")
    }

    /** Label pendek (judul, label tombol) yang akan dilaporkan ke pengguna / dikirim: saring seperlunya. */
    fun redactLabel(label: String): String = redact(label)

    /** Alamat halaman: buang rahasia di parameter dan fragmen, biarkan host dan path. */
    fun redactUrl(url: String): String = URL_SECRET_PARAM.replace(url) { m -> m.groupValues[1] + SECRET }

    internal fun luhn(digits: String): Boolean {
        if (digits.length !in 13..19) return false
        if (digits.all { it == digits[0] }) return false
        var sum = 0
        var alt = false
        for (i in digits.length - 1 downTo 0) {
            var d = digits[i] - '0'
            if (alt) { d *= 2; if (d > 9) d -= 9 }
            sum += d
            alt = !alt
        }
        return sum % 10 == 0
    }

    /** IBAN: cek mod 97 supaya kode biasa seperti "AB12 CD34" tidak ikut tersamar. */
    internal fun ibanOk(raw: String): Boolean {
        val s = raw.filter { !it.isWhitespace() }.uppercase()
        if (s.length !in 15..34) return false
        val r = s.substring(4) + s.substring(0, 4)
        var rem = 0
        for (c in r) {
            val v = if (c.isDigit()) (c - '0').toString() else (c - 'A' + 10).toString()
            for (ch in v) rem = (rem * 10 + (ch - '0')) % 97
        }
        return rem == 1
    }
}
