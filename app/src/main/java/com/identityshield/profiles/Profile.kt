package com.frostbyte.identityshield.profiles

import org.json.JSONObject
import java.util.TimeZone
import java.time.ZoneId
import com.frostbyte.identityshield.core.PrivacyPolicy

/** Identitas browser untuk WebView milik aplikasi ini saja. Semua field bisa diedit. */
data class Profile(
    val name: String = "Default",
    val userAgent: String = "",
    val platform: String = "Linux armv81",
    val language: String = "id-ID",
    val timezone: String = "Asia/Jakarta",
    val screenWidth: Int = 412,
    val screenHeight: Int = 915,
    val cores: Int = 8,
    val memoryGb: Int = 8,
    val canvasSeed: Int = 1,
    val blockWebRtc: Boolean = true,
    val proxy: String = "", // contoh: host:port (proxy milikmu sendiri), kosong = tanpa proxy
    val javaScriptEnabled: Boolean = true
) {
    fun timezoneOffsetMinutes(): Int =
        -(TimeZone.getTimeZone(timezone).getOffset(System.currentTimeMillis()) / 60000)

    /** Clamp persisted or imported browser settings before they reach WebView/JavaScript. */
    fun sanitized(): Profile {
        fun clean(value: String, max: Int) = value.filter { it >= ' ' && it != '\u007f' }.trim().take(max)
        val safeTimeZone = clean(timezone, 80).takeIf { value ->
            runCatching { ZoneId.of(value) }.isSuccess
        } ?: "Asia/Jakarta"
        val safeLanguage = clean(language, 40).takeIf {
            Regex("^[A-Za-z]{2,3}([_-][A-Za-z0-9]{2,8}){0,2}$").matches(it)
        } ?: "id-ID"
        return copy(
            name = clean(name, 40).ifBlank { "WRT Default" },
            userAgent = clean(userAgent, 512),
            platform = clean(platform, 64).ifBlank { "Android" },
            language = safeLanguage,
            timezone = safeTimeZone,
            screenWidth = screenWidth.coerceIn(240, 8192),
            screenHeight = screenHeight.coerceIn(320, 16384),
            cores = cores.coerceIn(1, 64),
            memoryGb = memoryGb.coerceIn(1, 128),
            proxy = clean(proxy, 256)
        )
    }

    fun toJson(): JSONObject = JSONObject().apply {
        put("name", name); put("userAgent", userAgent); put("platform", platform)
        put("language", language); put("timezone", timezone)
        put("screenWidth", screenWidth); put("screenHeight", screenHeight)
        put("cores", cores); put("memoryGb", memoryGb); put("canvasSeed", canvasSeed)
        put("blockWebRtc", blockWebRtc); put("proxy", proxy)
        put("javaScriptEnabled", javaScriptEnabled)
    }

    companion object {
        fun fromJson(o: JSONObject) = Profile(
            name = o.optString("name", "Default"),
            userAgent = o.optString("userAgent"),
            platform = o.optString("platform", "Linux armv81"),
            language = o.optString("language", "id-ID"),
            timezone = o.optString("timezone", "Asia/Jakarta"),
            screenWidth = o.optInt("screenWidth", 412),
            screenHeight = o.optInt("screenHeight", 915),
            cores = o.optInt("cores", 8),
            memoryGb = o.optInt("memoryGb", 8),
            canvasSeed = o.optInt("canvasSeed", 1),
            blockWebRtc = o.optBoolean("blockWebRtc", PrivacyPolicy.BLOCK_WEB_RTC),
            proxy = o.optString("proxy"),
            javaScriptEnabled = o.optBoolean("javaScriptEnabled", true)
        )
    }
}
