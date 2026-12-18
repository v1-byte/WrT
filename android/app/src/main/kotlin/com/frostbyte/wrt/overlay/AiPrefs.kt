package com.frostbyte.wrt.overlay

import android.content.Context
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.nio.ByteBuffer
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Pengaturan AI yang dibaca panel melayang. Flutter mengirimnya lewat
 * channel (setAiConfig); saklar on/off di tombol melayang menulis ke sini.
 * Kunci API dienkripsi AES-GCM dengan kunci yang disimpan di Android Keystore.
 */
object AiPrefs {
    private const val PREF = "wrt_ai"
    private const val KEY_ALIAS = "wrt_ai_config_key_v1"
    private const val KEY_ENCRYPTED = "key_enc"
    private const val KEY_LEGACY = "key"

    private fun p(ctx: Context) = ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE)

    fun enabled(ctx: Context) = p(ctx).getBoolean("enabled", true)
    fun readScreen(ctx: Context) = p(ctx).getBoolean("read_screen", true)
    fun provider(ctx: Context): String = when (p(ctx).getString("provider", "openai")) {
        "groq", "gemini", "nvidia", "cloudflare_worker" -> p(ctx).getString("provider", "openai")!!
        else -> "openai"
    }
    fun workerEndpoint(ctx: Context) = p(ctx).getString("worker_endpoint", "") ?: ""
    /** Izin eksplisit dari pengguna: AI boleh mengetuk/mengetik/menggulir di aplikasi lain. */
    fun agent(ctx: Context) = p(ctx).getBoolean("agent", false)

    /** true = langkah aman dijalankan tanpa tanya; langkah sensitif tetap selalu ditanya. */
    fun agentAuto(ctx: Context) = p(ctx).getBoolean("agent_auto", false)

    /**
     * Mode Pengaturan (opt-in, mati secara bawaan): AI boleh mengoperasikan layar
     * pengaturan sistem, izin, dan pemasang aplikasi. Selama menyala SETIAP langkah
     * agen meminta persetujuan, dan mode otomatis dimatikan.
     */
    fun agentSettings(ctx: Context) = p(ctx).getBoolean("agent_settings", false)

    /** Mode Ketat: setiap aksi AI minta izin, termasuk aksi baca-saja. Nyala secara bawaan. */
    fun strict(ctx: Context) = p(ctx).getBoolean("strict", true)

    fun setStrict(ctx: Context, v: Boolean) {
        p(ctx).edit().putBoolean("strict", v).apply()
    }

    /**
     * Mode Visual (opt-in, mati secara bawaan): untuk layar yang tidak terbaca sebagai teks (game, canvas,
     * WebView, tombol tanpa label) agen boleh melampirkan tangkapan layar ke penyedia AI dan mengetuk
     * berdasarkan gambar. Tangkapan layar TIDAK dikirim bila ada kolom kata sandi atau layar aman.
     */
    fun vision(ctx: Context) = p(ctx).getBoolean("vision", false)

    fun setVision(ctx: Context, v: Boolean) {
        p(ctx).edit().putBoolean("vision", v).apply()
    }

    /**
     * Ingatan (nyala secara bawaan): obrolan Kopilot dan catatan ringkas tiap tugas agen disimpan di perangkat,
     * terenkripsi dan disamarkan, 14 hari. Mematikannya juga menghapus semuanya. Isi layar TIDAK pernah disimpan.
     */
    fun memory(ctx: Context) = p(ctx).getBoolean("memory", true)

    fun setMemory(ctx: Context, v: Boolean) {
        p(ctx).edit().putBoolean("memory", v).apply()
        if (!v) MemoryStore.wipe(ctx)
    }

    /** Enkripsi untuk ingatan. Null bila Keystore tidak tersedia: lebih baik tidak menyimpan daripada menyimpan polos. */
    fun seal(plain: String): String? = try { encrypt(plain) } catch (_: Exception) { null }

    /** Kebalikan [seal]; null bila rusak atau kuncinya sudah hilang. */
    fun unseal(encoded: String): String? = try { decrypt(encoded) } catch (_: Exception) { null }

    /**
     * Tema W-Enggine di luar WRT: "wrt" (bawaan, ikut tema aplikasi WRT), "system", "dark", "light".
     * Nilai tak dikenal dibaca sebagai "wrt".
     */
    fun accent(ctx: Context): String = p(ctx).getString("overlay_accent", "orange") ?: "orange"

    fun setAccent(ctx: Context, v: String) {
        p(ctx).edit().putString("overlay_accent", v).apply()
    }

    fun blur(ctx: Context): Boolean = p(ctx).getBoolean("overlay_blur", true)

    fun setBlur(ctx: Context, v: Boolean) {
        p(ctx).edit().putBoolean("overlay_blur", v).apply()
    }

    fun overlayTheme(ctx: Context): String =
        OverlayTheme.normalize(p(ctx).getString("overlay_theme", OverlayTheme.WRT))

    fun setOverlayTheme(ctx: Context, v: String) {
        p(ctx).edit().putString("overlay_theme", OverlayTheme.normalize(v)).apply()
    }

    /** Efek partikel di latar kolom W-Enggine: "off", "saver", "full" (bawaan). Lihat [ParticleMode]. */
    fun particleMode(ctx: Context): String =
        ParticleMode.normalize(p(ctx).getString("overlay_particles", ParticleMode.FULL))

    fun setParticleMode(ctx: Context, v: String) {
        p(ctx).edit().putString("overlay_particles", ParticleMode.normalize(v)).apply()
    }

    /** Id bagian kolom W-Enggine yang dilipat, dipisah koma (lihat [Sections]). */
    fun collapsedSections(ctx: Context): String = p(ctx).getString("overlay_sections", "") ?: ""

    fun setCollapsedSections(ctx: Context, csv: String) {
        p(ctx).edit().putString("overlay_sections", csv).apply()
    }

    // ---- Router (Kecepatan WiFi di kolom W-Enggine) ----
    fun routerHost(ctx: Context): String = RouterHost.normalize(p(ctx).getString("router_host", RouterHost.DEFAULT))
    fun routerUser(ctx: Context): String = p(ctx).getString("router_user", "admin")?.ifBlank { "admin" } ?: "admin"

    /** Kata sandi router, dienkripsi dengan kunci Keystore seperti kunci API. Kosong = belum diisi. */
    fun routerPassword(ctx: Context): String = try {
        p(ctx).getString("router_pass_enc", null)?.let { decrypt(it) } ?: ""
    } catch (_: Exception) { "" }

    fun hasRouterPassword(ctx: Context) = !p(ctx).getString("router_pass_enc", null).isNullOrEmpty()

    /** [password] null = biarkan yang tersimpan; "" = hapus. */
    fun setRouter(ctx: Context, host: String, user: String, password: String?) {
        val e = p(ctx).edit()
            .putString("router_host", RouterHost.normalize(host))
            .putString("router_user", user.trim().ifBlank { "admin" })
        if (password != null) {
            if (password.isEmpty()) e.remove("router_pass_enc") else e.putString("router_pass_enc", encrypt(password))
        }
        e.apply()
    }

    /** Nilai asli router sebelum diubah (JSON; lihat [RouterBackup]). */
    fun routerBackup(ctx: Context): String = p(ctx).getString("router_backup", "") ?: ""
    fun setRouterBackup(ctx: Context, json: String) { p(ctx).edit().putString("router_backup", json).apply() }

    /** Saklar utama AICC (Pusat Kendali AI). Mati secara bawaan: agen tidak bisa mulai bila mati. */
    fun aicc(ctx: Context) = p(ctx).getBoolean("aicc", false)

    /** Langkah berisiko butuh sidik jari / kunci layar sebelum dijalankan (bila perangkat mendukung). */
    fun bioRisky(ctx: Context) = p(ctx).getBoolean("bio_risky", true)

    fun setBioRisky(ctx: Context, v: Boolean) {
        p(ctx).edit().putBoolean("bio_risky", v).apply()
    }

    /** Tekan Volume Bawah dua kali cepat = hentikan semua agen (hanya saat agen berjalan). */
    fun volStop(ctx: Context) = p(ctx).getBoolean("vol_stop", true)

    fun setVolStop(ctx: Context, v: Boolean) {
        p(ctx).edit().putBoolean("vol_stop", v).apply()
    }

    /** AiCC Pro: membuka fitur lanjutan. Mati secara bawaan; hanya penanda lokal di perangkat. */
    fun pro(ctx: Context) = p(ctx).getBoolean("pro", false)

    fun setPro(ctx: Context, v: Boolean) {
        // Keluar dari Pro otomatis mematikan Otomatis Penuh.
        val editor = p(ctx).edit().putBoolean("pro", v)
        if (!v) editor.putBoolean("auto_full", false)
        editor.apply()
    }

    /** Sudah pernah melihat penjelasan AiCC Pro (ditampilkan sekali sebelum Pro pertama kali dinyalakan). */
    fun proIntroSeen(ctx: Context) = p(ctx).getBoolean("pro_intro_seen", false)

    fun setProIntroSeen(ctx: Context) {
        p(ctx).edit().putBoolean("pro_intro_seen", true).apply()
    }

    /** Otomatis Penuh (khusus Pro): langkah aman jalan tanpa tanya dan Mode Ketat tidak menahan. */
    fun autoFull(ctx: Context) = pro(ctx) && p(ctx).getBoolean("auto_full", false)

    fun setAutoFull(ctx: Context, v: Boolean) {
        p(ctx).edit().putBoolean("auto_full", v && pro(ctx)).apply()
    }

    /**
     * Cakupan yang dicentang pengguna di kartu cakupan: AICC hanya menyentuh area ini.
     * Kosong secara bawaan, jadi tugas pertama selalu meminta pengguna memilih.
     */
    fun scopes(ctx: Context): Set<AiScope> =
        (p(ctx).getStringSet("scopes", emptySet()) ?: emptySet()).mapNotNull { AiScope.fromKey(it) }.toSet()

    fun setScopes(ctx: Context, scopes: Set<AiScope>) {
        p(ctx).edit().putStringSet("scopes", scopes.map { it.key }.toSet()).apply()
    }

    fun setAicc(ctx: Context, v: Boolean) {
        p(ctx).edit().putBoolean("aicc", v).apply()
    }

    fun setAgent(ctx: Context, agent: Boolean, auto: Boolean, settings: Boolean = false) {
        val set = agent && settings
        p(ctx).edit()
            .putBoolean("agent", agent)
            .putBoolean("agent_auto", agent && auto && !set)
            .putBoolean("agent_settings", set)
            .apply()
    }

    fun key(ctx: Context): String {
        val prefs = p(ctx)
        val encrypted = prefs.getString(KEY_ENCRYPTED, null)
        if (!encrypted.isNullOrBlank()) return try {
            decrypt(encrypted)
        } catch (_: Exception) {
            ""
        }

        // One-time migration from the pre-encryption native preference.
        val legacy = prefs.getString(KEY_LEGACY, null).orEmpty()
        if (legacy.isNotEmpty()) {
            return try {
                prefs.edit().putString(KEY_ENCRYPTED, encrypt(legacy)).remove(KEY_LEGACY).apply()
                legacy
            } catch (_: Exception) {
                ""
            }
        }
        return ""
    }

    fun model(ctx: Context): String {
        val m = p(ctx).getString("model", "") ?: ""
        return AiEndpoint.currentModel(provider(ctx), m)
    }

    fun setEnabled(ctx: Context, v: Boolean) {
        p(ctx).edit().putBoolean("enabled", v).apply()
    }

    /** Ganti model saja (dari panel Kopilot), tanpa menyentuh kunci API atau pengaturan lain. */
    fun setModel(ctx: Context, model: String) {
        p(ctx).edit().putString("model", model.trim()).apply()
    }

    fun setReadScreen(ctx: Context, v: Boolean) {
        p(ctx).edit().putBoolean("read_screen", v).apply()
    }

    /**
     * Penyedia cadangan: dipakai [AiHttp] bila penyedia utama gagal (kunci/saldo/gangguan). Kuncinya
     * dienkripsi sama seperti kunci utama. null = tidak ada cadangan.
     */
    fun fallback(ctx: Context): AiTarget? {
        val prefs = p(ctx)
        val prov = prefs.getString("fb_provider", "").orEmpty()
        val enc = prefs.getString("fb_key_enc", null)
        if (prov !in setOf("openai", "groq", "gemini", "nvidia") || enc.isNullOrBlank()) return null
        val key = try { decrypt(enc) } catch (_: Exception) { return null }
        if (key.isBlank()) return null
        val model = prefs.getString("fb_model", "").orEmpty().ifBlank { AiEndpoint.defaultModel(prov) }
        return AiTarget(prov, key, AiEndpoint.currentModel(prov, model))
    }

    fun setFallback(ctx: Context, provider: String, key: String, model: String) {
        val e = p(ctx).edit()
        try {
            val k = key.trim()
            if (provider !in setOf("openai", "groq", "gemini", "nvidia") || k.isEmpty()) {
                e.remove("fb_provider").remove("fb_key_enc").remove("fb_model")
            } else {
                e.putString("fb_provider", provider).putString("fb_key_enc", encrypt(k)).putString("fb_model", model.trim())
            }
        } catch (_: Exception) {
            e.remove("fb_provider").remove("fb_key_enc").remove("fb_model")
        }
        e.apply()
    }

    fun setConfig(ctx: Context, enabled: Boolean, readScreen: Boolean, key: String, model: String,
                  provider: String, workerEndpoint: String,
                  fbProvider: String = "", fbKey: String = "", fbModel: String = "") {
        setFallback(ctx, fbProvider, fbKey, fbModel)
        val safeProvider = when (provider) {
            "groq", "gemini", "nvidia", "cloudflare_worker" -> provider
            else -> "openai"
        }
        val safeModel = model.trim().takeIf { it.isNotEmpty() && !it.startsWith("openrouter/") }
            ?: AiEndpoint.defaultModel(safeProvider)
        val editor = p(ctx).edit()
            .putBoolean("enabled", enabled)
            .putBoolean("read_screen", readScreen)
            .putString("provider", safeProvider)
            .putString("worker_endpoint", workerEndpoint.trim())
            .putString("model", safeModel)
            .remove(KEY_LEGACY)
        try {
            val trimmed = key.trim()
            if (trimmed.isEmpty()) editor.remove(KEY_ENCRYPTED)
            else editor.putString(KEY_ENCRYPTED, encrypt(trimmed))
            editor.apply()
        } catch (_: Exception) {
            // Never persist an unencrypted fallback if Keystore is unavailable.
            editor.remove(KEY_ENCRYPTED).apply()
        }
    }

    private fun secretKey(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        check(Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) { "Android Keystore AES requires API 23+" }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true)
                .build()
        )
        return generator.generateKey()
    }

    private fun encrypt(plain: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, secretKey())
        val iv = cipher.iv
        val encrypted = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
        val packed = ByteBuffer.allocate(1 + iv.size + encrypted.size)
            .put(iv.size.toByte()).put(iv).put(encrypted).array()
        return Base64.encodeToString(packed, Base64.NO_WRAP)
    }

    private fun decrypt(encoded: String): String {
        val packed = Base64.decode(encoded, Base64.NO_WRAP)
        val buffer = ByteBuffer.wrap(packed)
        val ivSize = buffer.get().toInt() and 0xff
        require(ivSize in 12..16 && buffer.remaining() > ivSize) { "Invalid encrypted AI key" }
        val iv = ByteArray(ivSize).also(buffer::get)
        val ciphertext = ByteArray(buffer.remaining()).also(buffer::get)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, secretKey(), GCMParameterSpec(128, iv))
        return cipher.doFinal(ciphertext).toString(Charsets.UTF_8)
    }
}
