package com.frostbyte.wrt.overlay

import android.content.Context
import android.content.res.Configuration

/**
 * Tema W-Enggine di luar WRT (panel obrolan AICC dan menu pengaturannya).
 *
 * Empat pilihan, disimpan di [AiPrefs.overlayTheme]:
 *  - [WRT]    : ikut pilihan tema di aplikasi WRT (perilaku lama, jadi bawaan)
 *  - [SYSTEM] : ikut mode gelap/terang sistem Android
 *  - [DARK]   : selalu gelap
 *  - [LIGHT]  : selalu terang
 *
 * Semua logika dipisah dari Context supaya bisa diuji tanpa perangkat.
 */
internal object OverlayTheme {
    const val WRT = "wrt"
    const val SYSTEM = "system"
    const val DARK = "dark"
    const val LIGHT = "light"

    val MODES = listOf(WRT, SYSTEM, DARK, LIGHT)

    /** Nilai tak dikenal (atau kosong) jatuh ke [WRT], sama seperti sebelum pengaturan ini ada. */
    fun normalize(raw: String?): String = if (raw != null && raw in MODES) raw else WRT

    fun label(mode: String): String = when (normalize(mode)) {
        SYSTEM -> "Sistem"
        DARK -> "Gelap"
        LIGHT -> "Terang"
        else -> "Ikut WRT"
    }

    fun describe(mode: String): String = when (normalize(mode)) {
        SYSTEM -> "Mengikuti mode gelap/terang Android."
        DARK -> "Selalu gelap."
        LIGHT -> "Selalu terang."
        else -> "Mengikuti tema yang dipilih di aplikasi WRT."
    }

    /**
     * @param mode pilihan di pengaturan W-Enggine
     * @param wrtMode nilai "wrt_theme_mode" dari aplikasi WRT (system / dark / light)
     * @param systemNight true bila sistem Android sedang mode gelap
     */
    fun resolveDark(mode: String?, wrtMode: String?, systemNight: Boolean): Boolean =
        when (normalize(mode)) {
            DARK -> true
            LIGHT -> false
            SYSTEM -> systemNight
            else -> when (wrtMode) {
                "dark" -> true
                "light" -> false
                else -> systemNight
            }
        }

    /** Tema yang berlaku sekarang untuk panel dan menu W-Enggine: pilihan pengguna, tema WRT, dan mode sistem. */
    fun isDark(ctx: Context): Boolean {
        val wrtMode = try {
            ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getString("flutter.wrt_theme_mode", "system")
        } catch (_: Exception) {
            "system"
        }
        val night = (ctx.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES
        return resolveDark(AiPrefs.overlayTheme(ctx), wrtMode, night)
    }

    /** Warna menu pengaturan/PIN ([AiDrawer]). Gelap = warna lama, terang = padanan hangatnya. */
    class DrawerInk(
        val bg: Int, val btn: Int, val btnIn: Int, val stroke: Int,
        val txt: Int, val muted: Int, val tabIdle: Int,
        /** Teks di atas tombol yang terisi (oranye/emas tua), sama di kedua tema. */
        val onFill: Int,
        val dark: Boolean,
    ) {
        /**
         * Warna teks untuk aksen hijau/kuning/merah/emas. Di tema terang versi aslinya terlalu pucat di atas latar
         * krem, jadi dipetakan ke versi yang lebih tua; warna lain dibiarkan.
         */
        fun accentText(c: Int): Int {
            if (dark) return c
            return when (c) {
                AiccColors.SAFE -> LIGHT_SAFE
                AiccColors.WARN -> LIGHT_GOLD
                AiccColors.DANGER -> LIGHT_DANGER
                AiccColors.GOLD -> LIGHT_GOLD
                else -> c
            }
        }
    }

    /** Pilihan aktif di baris tema kolom W-Enggine: oranye tua + teks putih, terbaca di kedua tema. */
    const val SELECTED_FILL = 0xFFA83E00.toInt()
    const val SELECTED_TEXT = 0xFFFFFFFF.toInt()

    const val LIGHT_SAFE = 0xFF14793F.toInt()
    const val LIGHT_DANGER = 0xFFC62828.toInt()
    const val LIGHT_GOLD = 0xFF7A4F00.toInt()

    val DARK_INK = DrawerInk(
        bg = 0xF2221C18.toInt(), btn = 0xFF3A2F27.toInt(), btnIn = 0xFF4A3A2E.toInt(),
        stroke = 0xFF6D5340.toInt(), txt = 0xFFFFF3E0.toInt(), muted = 0xFFD7BFA8.toInt(),
        tabIdle = 0x33FFFFFF, onFill = 0xFFFFF3E0.toInt(), dark = true,
    )

    val LIGHT_INK = DrawerInk(
        bg = 0xF2FBF7F2.toInt(), btn = 0xFFF1E8DE.toInt(), btnIn = 0xFFE6D9CA.toInt(),
        stroke = 0xFFC8B5A2.toInt(), txt = 0xFF1F1812.toInt(), muted = 0xFF55463A.toInt(),
        tabIdle = 0x1A000000, onFill = 0xFFFFF3E0.toInt(), dark = false,
    )

    fun ink(dark: Boolean): DrawerInk = if (dark) DARK_INK else LIGHT_INK

    /**
     * Warna kapsul W-Enggine dan kolom rincinya (bagian yang melayang di atas aplikasi lain).
     * Gelap = warna lama persis, terang = padanan yang terbaca di atas wallpaper terang.
     * Logo W-Enggine selalu tampil di kedua tema: [primary] mewarnai "Enggine" dan [orange] mewarnai "W" ([LogoTint]).
     */
    class EnginePalette(
        val dark: Boolean,
        val primary: Int, val muted: Int,
        val bgTop: Int, val bgBottom: Int, val edge: Int, val barOff: Int,
        val divider: Int, val pillFill: Int, val pillStroke: Int,
        val aiccFill: Int, val aiccStroke: Int,
        val card: Int, val cardStroke: Int,
        val orange: Int, val good: Int, val amber: Int, val red: Int, val gray: Int, val unknown: Int,
    )

    val DARK_ENGINE = EnginePalette(
        dark = true,
        primary = 0xFFF2F4F8.toInt(), muted = 0xFFA3ABB8.toInt(),
        bgTop = 0xF0161A21.toInt(), bgBottom = 0xF00D1015.toInt(),
        edge = 0x2EFFFFFF, barOff = 0x26FFFFFF,
        divider = 0x22FFFFFF, pillFill = 0x1AFFFFFF, pillStroke = 0x33FFFFFF,
        aiccFill = 0x1AFF9800, aiccStroke = 0x55FF9800,
        card = 0xF2101318.toInt(), cardStroke = 0x33FFFFFF,
        orange = 0xFFFF8A1F.toInt(), good = 0xFF34D399.toInt(), amber = 0xFFFBBF24.toInt(),
        red = 0xFFF87171.toInt(), gray = 0xFF8A8F98.toInt(), unknown = 0xFF9AA3B2.toInt(),
    )

    val LIGHT_ENGINE = EnginePalette(
        dark = false,
        primary = 0xFF1F1812.toInt(), muted = 0xFF55463A.toInt(),
        bgTop = 0xF2FFFFFF.toInt(), bgBottom = 0xF2F1EDE8.toInt(),
        edge = 0x33000000, barOff = 0x26000000,
        divider = 0x22000000, pillFill = 0x0F000000, pillStroke = 0x33000000,
        aiccFill = 0x1AFF9800, aiccStroke = 0x88E65100.toInt(),
        card = 0xF2FBF7F2.toInt(), cardStroke = 0x33000000,
        orange = 0xFFA83E00.toInt(), good = 0xFF0F6B36.toInt(), amber = LIGHT_GOLD,
        red = 0xFFB71C1C.toInt(), gray = 0xFF4F5661.toInt(), unknown = 0xFF4A5565.toInt(),
    )

    fun engine(dark: Boolean): EnginePalette = if (dark) DARK_ENGINE else LIGHT_ENGINE

    val ACCENTS = listOf("orange", "blue", "green", "purple")

    fun accentLabel(a: String): String = when (a) {
        "blue" -> "Biru"
        "green" -> "Toska"
        "purple" -> "Ungu"
        else -> "Oranye"
    }

    /** Isi pilihan aktif: cukup tua supaya teks putih terbaca. */
    fun accentFill(a: String): Int = when (a) {
        "blue" -> 0xFF1D4ED8.toInt()
        "green" -> 0xFF0F6E6A.toInt()
        "purple" -> 0xFF6D28D9.toInt()
        else -> SELECTED_FILL
    }

    private val accented = HashMap<String, EnginePalette>()

    /** Palet dengan warna aksen pilihan; instans yang sama untuk pilihan yang sama. */
    fun engine(dark: Boolean, accent: String): EnginePalette {
        val base = engine(dark)
        if (accent == "orange" || accent !in ACCENTS) return base
        val c = if (!dark) accentFill(accent) else when (accent) {
            "blue" -> 0xFF60A5FA.toInt()
            "green" -> 0xFF2DD4BF.toInt()
            else -> 0xFFA78BFA.toInt()
        }
        return accented.getOrPut("$dark$accent") {
            with(base) {
                EnginePalette(
                    dark, primary, muted, bgTop, bgBottom, edge, barOff, divider, pillFill, pillStroke,
                    (c and 0xFFFFFF) or 0x1A000000, (c and 0xFFFFFF) or 0x66000000,
                    card, cardStroke, c, good, amber, red, gray, unknown,
                )
            }
        }
    }
}
