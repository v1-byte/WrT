package com.frostbyte.wrt.overlay

import android.content.Context
import java.security.MessageDigest
import java.security.SecureRandom

/**
 * PIN gerbang AICC. Disimpan sebagai SHA-256 dengan salt acak, tidak pernah dalam teks biasa.
 * Setelah 5 kali salah, input dikunci 30 detik. Ini gerbang di dalam aplikasi, bukan pengaman
 * terhadap orang yang sudah punya akses root ke perangkat.
 */
object AiPinLock {
    enum class Result { OK, WRONG, LOCKED }

    private const val PREF = "wrt_aicc_lock"
    private const val MAX_FAILS = 5
    private const val LOCK_MS = 30_000L

    private fun p(ctx: Context) = ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE)

    fun isSet(ctx: Context): Boolean = p(ctx).getString("hash", null) != null

    fun setPin(ctx: Context, pin: String) {
        val salt = ByteArray(16).also { SecureRandom().nextBytes(it) }
        val saltHex = salt.joinToString("") { "%02x".format(it) }
        p(ctx).edit()
            .putString("salt", saltHex)
            .putString("hash", digest(saltHex, pin))
            .putInt("fails", 0)
            .putLong("lockedUntil", 0L)
            .apply()
    }

    fun verify(ctx: Context, pin: String): Result {
        val sp = p(ctx)
        val now = System.currentTimeMillis()
        if (now < sp.getLong("lockedUntil", 0L)) return Result.LOCKED
        val salt = sp.getString("salt", null) ?: return Result.WRONG
        val stored = sp.getString("hash", null) ?: return Result.WRONG
        if (MessageDigest.isEqual(stored.toByteArray(), digest(salt, pin).toByteArray())) {
            sp.edit().putInt("fails", 0).putLong("lockedUntil", 0L).apply()
            return Result.OK
        }
        val fails = sp.getInt("fails", 0) + 1
        val editor = sp.edit()
        if (fails >= MAX_FAILS) {
            editor.putInt("fails", 0).putLong("lockedUntil", now + LOCK_MS)
        } else {
            editor.putInt("fails", fails)
        }
        editor.apply()
        return Result.WRONG
    }

    fun attemptsLeft(ctx: Context): Int = (MAX_FAILS - p(ctx).getInt("fails", 0)).coerceAtLeast(0)

    fun lockSecondsLeft(ctx: Context): Long =
        ((p(ctx).getLong("lockedUntil", 0L) - System.currentTimeMillis()) / 1000).coerceAtLeast(0)

    private fun digest(salt: String, pin: String): String =
        MessageDigest.getInstance("SHA-256").digest((salt + ":" + pin).toByteArray())
            .joinToString("") { "%02x".format(it) }
}
