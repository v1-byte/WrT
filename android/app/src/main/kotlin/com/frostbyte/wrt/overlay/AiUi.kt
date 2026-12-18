package com.frostbyte.wrt.overlay

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.TextView

private const val SPOKEN_PUNCT = ".,:;!?()[]-–/%&'’_"

/**
 * Teks yang dibacakan pembaca layar: huruf, angka, dan tanda baca biasa. Emoji dan simbol
 * dibuang, supaya "⏹ Hentikan" terdengar "Hentikan" dan "📋 Salin" terdengar "Salin".
 */
/**
 * Membuang emoji dan pictograf dari teks yang TAMPIL di panel AICC. Data internal (kode status,
 * [StepState.icon], tally) tidak diubah, jadi logika yang mencocokkan teks tetap bekerja.
 */
private val PICTOGRAPH_RE = Regex("(?:[\\x{1F000}-\\x{1FAFF}\\x{2300}-\\x{23FF}\\x{2600}-\\x{27BF}\\x{2B00}-\\x{2BFF}\\x{FE0F}\\x{200D}\\x{21A9}\\x{21AA}\\x{21BB}\\x{21B3}]+ ?)")
internal fun stripPictographs(s: CharSequence): String =
    PICTOGRAPH_RE.replace(s, "").replace(Regex(" +\n"), "\n").trimEnd()

internal fun spokenLabel(label: String): String =
    label.filter { it.isLetterOrDigit() || it.isWhitespace() || it in SPOKEN_PUNCT }
        .replace(Regex("\\s+"), " ")
        .trim()

/** Buka WRT di layar utamanya. Pengaturan → Kopilot AI berada di dalam aplikasi ini. */
internal fun openWrtApp(ctx: Context) {
    val i = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName) ?: return
    startSafely(ctx, i)
}

/** Izin "Tampil di atas aplikasi lain" untuk WRT. */
internal fun openOverlaySettings(ctx: Context) {
    startSafely(ctx, Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, pkgUri(ctx)))
}

/** Izin "Akses ke semua file" (Android 11 ke atas). Bila tidak tersedia, halaman info aplikasi. */
internal fun openAllFilesSettings(ctx: Context) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
        startSafely(ctx, Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, pkgUri(ctx)))
    ) return
    startSafely(ctx, Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkgUri(ctx)))
}

/** True bila WRT dikecualikan dari penghemat baterai (supaya layanan Aksesibilitas dan agen tidak dimatikan sistem). */
internal fun isBatteryExempt(ctx: Context): Boolean = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) true else try {
    (ctx.getSystemService(Context.POWER_SERVICE) as android.os.PowerManager).isIgnoringBatteryOptimizations(ctx.packageName)
} catch (_: Exception) {
    false
}

/** Minta pengecualian baterai; bila tidak bisa dibuka, daftar pengaturan optimasi baterai. */
internal fun openBatterySettings(ctx: Context) {
    if (startSafely(ctx, Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, pkgUri(ctx)))) return
    startSafely(ctx, Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
}

private fun pkgUri(ctx: Context): Uri = Uri.parse("package:${ctx.packageName}")

/** Mulai halaman sistem atau aplikasi dari layanan overlay. Mengembalikan false bila halaman tidak ada. */
private fun startSafely(ctx: Context, i: Intent): Boolean {
    i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    return try {
        ctx.startActivity(i)
        true
    } catch (_: Exception) {
        false
    }
}

/** Warna tab profil: ungu untuk Kopilot, oranye untuk AICC. */
internal const val PROFILE_KOPILOT = 0xFF5B3FD0.toInt()
internal const val PROFILE_AICC = 0xFFE65100.toInt()

/**
 * Pemilih dua profil di bagian atas menu AI: [Kopilot] dan [AICC]. Tab yang aktif berwarna,
 * mengetuk tab lain memindahkan menu ke profil itu. [active]: 0 = Kopilot, 1 = AICC.
 * [showKopilot] = false (di luar WRT): hanya tab AICC yang ada, selalu aktif dan tidak bisa diketuk.
 */
internal fun profileTabs(
    ctx: Context,
    active: Int,
    textColor: Int,
    idleBg: Int,
    onKopilot: () -> Unit,
    onAicc: () -> Unit,
    showKopilot: Boolean = true,
): LinearLayout {
    val d = ctx.resources.displayMetrics.density
    fun dp(v: Int) = (v * d).toInt()
    fun pill(c: Int) = GradientDrawable().apply { setColor(c); cornerRadius = dp(18).toFloat() }
    val row = LinearLayout(ctx).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        background = pill(idleBg)
        setPadding(dp(2), dp(2), dp(2), dp(2))
    }
    // Tab berupa gambar, bukan teks: kepala robot untuk Kopilot, logo AiC-C untuk AICC.
    fun tab(kopilot: Boolean, on: Boolean, color: Int, tap: () -> Unit) = LinearLayout(ctx).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER
        minimumHeight = dp(40)
        minimumWidth = dp(60)
        setPadding(dp(8), dp(2), dp(8), dp(2))
        alpha = if (on) 1f else 0.55f
        if (on) background = GradientDrawable().apply {
            setColor(0xFF14100C.toInt())
            cornerRadius = dp(18).toFloat()
            setStroke(dp(2), color)
        }
        val label = if (kopilot) "Kopilot" else "AICC"
        contentDescription = if (on) "$label, profil aktif" else "Pindah ke $label"
        if (kopilot) {
            addView(MascotView(ctx, animated = on), LinearLayout.LayoutParams(dp(28), dp(26)))
        } else {
            addView(aiccLogoView(ctx, 22).apply {
                scaleType = android.widget.ImageView.ScaleType.CENTER_INSIDE
                contentDescription = null
                importantForAccessibility = android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO
            })
        }
        layoutParams = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT
        )
        if (!on) setOnClickListener { tap() }
    }
    if (showKopilot) row.addView(tab(true, active == 0, PROFILE_KOPILOT, onKopilot))
    row.addView(tab(false, active == 1 || !showKopilot, PROFILE_AICC, onAicc))
    return row
}
