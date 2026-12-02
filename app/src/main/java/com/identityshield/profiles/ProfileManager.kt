package com.frostbyte.identityshield.profiles

import android.content.Context
import kotlin.random.Random

/** Menyimpan & mengacak profil. Hanya berlaku untuk browser di dalam aplikasi ini. */
class ProfileManager(context: Context) {
    private val prefs = context.applicationContext
        .getSharedPreferences("identity_shield_profiles", Context.MODE_PRIVATE)

    fun active(): Profile {
        val raw = prefs.getString("active", null)
        if (raw == null) return randomize().sanitized().also { save(it) }
        return runCatching { Profile.fromJson(org.json.JSONObject(raw)).sanitized() }
            .getOrElse { Profile().sanitized() }
            .also { save(it) }
    }

    fun save(p: Profile) {
        prefs.edit().putString("active", p.sanitized().toJson().toString()).apply()
    }

    /** Buat profil acak baru dari preset perangkat Android yang umum. */
    fun randomize(): Profile {
        val d = PRESETS.random()
        val tz = TIMEZONES.random()
        return Profile(
            name = d.model,
            userAgent = "Mozilla/5.0 (Linux; Android ${d.android}; ${d.model}) AppleWebKit/537.36 " +
                "(KHTML, like Gecko) Chrome/${d.chrome} Mobile Safari/537.36",
            language = tz.second,
            timezone = tz.first,
            screenWidth = d.w, screenHeight = d.h,
            cores = listOf(4, 6, 8).random(), memoryGb = listOf(4, 6, 8).random(),
            canvasSeed = Random.nextInt(1, Int.MAX_VALUE),
            blockWebRtc = true,
            proxy = savedProxy()
        ).sanitized()
    }

    fun randomizeAndSave(): Profile = randomize().also { save(it) }

    private fun savedProxy(): String = runCatching {
        prefs.getString("active", null)?.let { Profile.fromJson(org.json.JSONObject(it)).proxy }
    }.getOrNull().orEmpty()

    private data class Preset(val model: String, val android: Int, val chrome: String, val w: Int, val h: Int)

    companion object {
        private val PRESETS = listOf(
            Preset("Pixel 8", 14, "131.0.0.0", 412, 915),
            Preset("Pixel 7", 14, "130.0.0.0", 412, 915),
            Preset("SM-S918B", 14, "131.0.0.0", 412, 915),
            Preset("SM-A546E", 13, "129.0.0.0", 412, 915),
            Preset("23049PCD8G", 13, "128.0.0.0", 393, 873),
            Preset("CPH2451", 14, "130.0.0.0", 412, 919)
        )
        private val TIMEZONES = listOf(
            "Asia/Jakarta" to "id-ID", "Asia/Makassar" to "id-ID",
            "Asia/Singapore" to "en-SG", "Asia/Kuala_Lumpur" to "ms-MY",
            "Europe/London" to "en-GB", "America/New_York" to "en-US"
        )
    }
}
