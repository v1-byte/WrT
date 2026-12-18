package com.frostbyte.wrt.overlay

/**
 * Cakupan, tingkat akses, dan rencana AICC ("Sebelum membaca atau mengubah").
 *
 * - [AiScope]: area yang boleh disentuh AICC. Yang tidak dicentang ditolak di [AiAgent], bukan
 *   sekadar disembunyikan dari AI.
 * - [AiTier]: 🟢 baca saja, 🟡 ubah dengan cadangan ke tong WRT, 🔴 sistem (PIN atau sidik jari per langkah).
 * - [PlanKind] / [PlanStep] / [ApprovedPlan]: kartu rencana yang boleh dicoret pengguna sebelum mulai.
 * - [ApprovalRequest]: isi kartu persetujuan (tingkat + pratinjau sebelum/sesudah).
 *
 * Semua logika di file ini murni (tanpa tampilan) supaya mudah diuji.
 */
enum class AiScope(val key: String, val icon: String, val label: String, val desc: String) {
    UNDUHAN("unduhan", "📥", "Unduhan", "Folder Unduhan dan galeri foto: pindai, tong WRT, pasang APK"),
    APK("apk", "📦", "APK terpasang", "Daftar dan info aplikasi yang terpasang"),
    PENGATURAN("pengaturan", "📱", "Pengaturan HP", "Membuka layar pengaturan; mengubahnya hanya di Mode Pengaturan"),
    SISTEM("sistem", "🛡", "Sistem (baca saja)", "Status perangkat dan info sistem, tanpa mengubah apa pun");

    companion object {
        fun fromKey(k: String): AiScope? = values().firstOrNull { it.key == k }
    }
}

enum class AiTier(val dot: String, val label: String, val color: Int, val hint: String) {
    GREEN("🟢", "Baca saja", AiccColors.SAFE, "Tidak mengubah apa pun."),
    YELLOW("🟡", "Ubah + cadangan", AiccColors.WARN, "Mengubah sesuatu; berkas dicadangkan ke tong WRT lebih dulu."),
    RED("🔴", "Sistem", AiccColors.DANGER, "File sistem atau tanpa cadangan: wajib PIN atau sidik jari di setiap langkah.");

    /** Pendek untuk chip: "🟢 Baca saja". */
    val chip: String get() = "$dot $label"
}

/** Jenis langkah di kartu rencana. Menentukan tingkat risiko dan cakupan yang dibutuhkan. */
enum class PlanKind(
    val key: String,
    val tier: AiTier,
    val scopes: Set<AiScope>,
    val summary: String,
) {
    DEVICE_STATUS("device_status", AiTier.GREEN, setOf(AiScope.SISTEM), "cek status perangkat"),
    LIST_APPS("list_apps", AiTier.GREEN, setOf(AiScope.APK), "daftar aplikasi terpasang"),
    SCAN_DOWNLOADS("scan_downloads", AiTier.GREEN, setOf(AiScope.UNDUHAN), "pindai Unduhan (baca saja)"),
    SCAN_PHOTOS("scan_photos", AiTier.GREEN, setOf(AiScope.UNDUHAN), "pindai galeri (baca saja)"),
    SHELL_READ("shell_read", AiTier.GREEN, emptySet(), "perintah sandbox yang hanya membaca"),
    OPEN_APP_INFO("open_app_info", AiTier.GREEN, setOf(AiScope.APK), "buka info/izin aplikasi untuk dibaca"),
    OPEN_SETTINGS("open_settings", AiTier.GREEN, setOf(AiScope.PENGATURAN), "buka layar pengaturan"),
    SCREEN("screen", AiTier.GREEN, emptySet(), "navigasi layar biasa"),
    TRASH_FILES("trash_files", AiTier.YELLOW, setOf(AiScope.UNDUHAN), "pindahkan berkas ke tong WRT"),
    RESTORE_FILES("restore_files", AiTier.YELLOW, setOf(AiScope.UNDUHAN), "pulihkan berkas dari tong WRT"),
    SHELL_WRITE("shell_write", AiTier.YELLOW, emptySet(), "perintah sandbox yang menulis"),
    SETTINGS_CHANGE("settings_change", AiTier.RED, setOf(AiScope.PENGATURAN), "mengubah pengaturan/izin di layar sistem"),
    INSTALL_APK("install_apk", AiTier.RED, setOf(AiScope.UNDUHAN, AiScope.APK), "pasang APK lewat pemasang sistem"),
    DELETE_PHOTOS("delete_photos", AiTier.RED, setOf(AiScope.UNDUHAN), "hapus foto lewat dialog sistem (tanpa cadangan)");

    companion object {
        fun fromKey(k: String): PlanKind? {
            val key = k.trim().lowercase()
            return values().firstOrNull { it.key == key }
        }
    }
}

/**
 * Satu baris di kartu rencana. [struck] = dicoret pengguna. [blocked] != null = langkah di luar
 * cakupan/mode: tampil redup dan tidak bisa dipilih, dan dianggap dicoret.
 */
class PlanStep(
    val n: Int,
    val title: String,
    val kind: PlanKind,
    var struck: Boolean = false,
    val blocked: String? = null,
) {
    val tier: AiTier get() = kind.tier
    val active: Boolean get() = !struck && blocked == null
}

/**
 * Rencana yang disetujui pengguna beserta cakupannya. [steps] kosong = dijalankan tanpa rencana
 * (cakupan tetap ditegakkan).
 */
class ApprovedPlan(val steps: List<PlanStep>, val scopes: Set<AiScope>) {
    val hasPlan: Boolean get() = steps.isNotEmpty()
    private val keptKinds: Set<PlanKind> = steps.filter { it.active }.map { it.kind }.toSet()
    private val droppedKinds: Set<PlanKind> =
        steps.filter { !it.active }.map { it.kind }.toSet() - keptKinds

    /**
     * Alasan penolakan bila aksi berjenis [kind] tidak boleh jalan menurut rencana, atau null.
     * Berlaku hanya bila ada rencana: (a) jenis yang dicoret, (b) jenis yang mengubah sesuatu
     * (kuning/merah) tetapi tidak ada di langkah yang dipertahankan.
     */
    fun blockReason(kind: PlanKind): String? {
        if (!hasPlan || kind == PlanKind.SCREEN) return null
        if (kind in droppedKinds) return "langkah “${kind.summary}” dicoret dari rencana"
        if (kind.tier != AiTier.GREEN && kind !in keptKinds) return "“${kind.summary}” tidak ada di rencana yang disetujui"
        return null
    }

    /** Ringkasan untuk prompt model: urutan rencana dan langkah yang dicoret. */
    fun promptText(): String {
        if (!hasPlan) return ""
        val sb = StringBuilder("RENCANA YANG DISETUJUI PENGGUNA (ikuti urutannya; jangan menambah langkah yang mengubah sesuatu di luar rencana):\n")
        steps.filter { it.active }.forEach { sb.append("${it.n}. ${it.title} [${it.tier.label}]\n") }
        val out = steps.filter { !it.active }
        if (out.isNotEmpty()) {
            sb.append("DICORET/DILARANG (jangan dikerjakan): ")
            sb.append(out.joinToString("; ") { "${it.n}. ${it.title}" }).append('\n')
        }
        sb.append("CAKUPAN DIIZINKAN: ")
            .append(if (scopes.isEmpty()) "(tidak ada)" else scopes.joinToString(", ") { it.label }).append('\n')
        return sb.toString()
    }
}

/** Kartu persetujuan satu langkah. [before]/[after] = pratinjau berdampingan (boleh kosong). */
class ApprovalRequest(
    val desc: String,
    val sensitive: Boolean,
    val tier: AiTier,
    val before: String? = null,
    val after: String? = null,
)

object AiAccess {
    private val UI_TYPES = setOf("tap", "type", "long_press", "submit", "tap_xy")
    private const val PKG_PLAY = "com.android.vending"

    /** Perintah shell yang membaca info sistem (butuh cakupan Sistem), bukan sekadar isi sandbox. */
    private val SYSTEM_SHELL = setOf("getprop", "uname", "id", "df")

    /** Cakupan yang dibutuhkan sebuah aksi. Kosong = tidak butuh cakupan tertentu. */
    fun requiredScopes(type: String, text: String, pkg: String, onSettings: Boolean, onGated: Boolean): Set<AiScope> =
        when (type) {
            "device_status" -> setOf(AiScope.SISTEM)
            "list_apps", "app_info" -> setOf(AiScope.APK)
            "scan_cleanup", "scan_photos", "trash_group", "restore_trash", "delete_photos" -> setOf(AiScope.UNDUHAN)
            "install_apk" -> setOf(AiScope.UNDUHAN, AiScope.APK)
            "open_settings", "quick_settings" -> setOf(AiScope.PENGATURAN)
            "notifications" -> setOf(AiScope.SISTEM)
            "shell" ->
                if (ShellSandbox.firstWord(text) in SYSTEM_SHELL) setOf(AiScope.SISTEM) else emptySet()
            in UI_TYPES -> when {
                onSettings -> setOf(AiScope.PENGATURAN)
                onGated && pkg == PKG_PLAY -> setOf(AiScope.APK)
                onGated -> setOf(AiScope.PENGATURAN)
                else -> emptySet()
            }
            else -> emptySet()
        }

    /** Jenis langkah untuk aksi yang sedang dijalankan (dicocokkan dengan rencana). */
    fun kindOf(type: String, text: String, onSettings: Boolean, onGated: Boolean): PlanKind = when (type) {
        "device_status" -> PlanKind.DEVICE_STATUS
        "list_apps" -> PlanKind.LIST_APPS
        "scan_cleanup" -> PlanKind.SCAN_DOWNLOADS
        "scan_photos" -> PlanKind.SCAN_PHOTOS
        "app_info" -> PlanKind.OPEN_APP_INFO
        "open_settings" -> PlanKind.OPEN_SETTINGS
        "trash_group" -> PlanKind.TRASH_FILES
        "restore_trash" -> PlanKind.RESTORE_FILES
        "install_apk" -> PlanKind.INSTALL_APK
        "delete_photos" -> PlanKind.DELETE_PHOTOS
        "shell" -> if (ShellSandbox.isWrite(text)) PlanKind.SHELL_WRITE else PlanKind.SHELL_READ
        "quick_settings" -> PlanKind.SETTINGS_CHANGE
        in UI_TYPES -> if (onSettings || onGated) PlanKind.SETTINGS_CHANGE else PlanKind.SCREEN
        else -> PlanKind.SCREEN
    }

    /**
     * Tingkat akses sebuah aksi. [onSystemScreen]: layar pengaturan/izin/pemasang atau aplikasi gerbang
     * (Play Store, SystemUI). [risky]: penilaian kata sensitif di [AgentRisk].
     * Tingkat ini hanya menambah syarat (cadangan, PIN/sidik jari); aturan persetujuan lama tetap berlaku.
     */
    fun tierOf(type: String, text: String, onSystemScreen: Boolean, risky: Boolean): AiTier = when {
        type == "install_apk" || type == "delete_photos" -> AiTier.RED
        type == "quick_settings" -> AiTier.RED
        type in UI_TYPES && onSystemScreen -> AiTier.RED
        type == "trash_group" || type == "restore_trash" -> AiTier.YELLOW
        type == "shell" -> if (ShellSandbox.isWrite(text)) AiTier.YELLOW else AiTier.GREEN
        type == "open_settings" || type == "app_info" -> AiTier.GREEN
        risky -> AiTier.YELLOW
        else -> AiTier.GREEN
    }

    /**
     * Cara verifikasi yang akan diminta untuk langkah 🔴, sesuai yang tersedia: "PIN atau sidik jari",
     * "sidik jari/kunci layar", "PIN", atau null bila keduanya belum ada (langkah merah akan dilewati).
     * Mengikuti urutan di kartu persetujuan: verifikasi perangkat dulu, PIN AICC sebagai cadangan.
     */
    fun verifyHint(bioAvailable: Boolean, pinSet: Boolean): String? = when {
        bioAvailable && pinSet -> "PIN atau sidik jari"
        bioAvailable -> "sidik jari/kunci layar"
        pinSet -> "PIN"
        else -> null
    }

    /** Nomor langkah 🔴 yang masih aktif di [steps], berurutan. */
    fun redStepNumbers(steps: List<PlanStep>): List<Int> =
        steps.filter { it.active && it.tier == AiTier.RED }.map { it.n }

    /** Teks galat untuk cakupan yang kurang, atau null bila semua tercentang. */
    fun missingScopeMessage(needed: Set<AiScope>, allowed: Set<AiScope>): String? {
        val missing = needed - allowed
        if (missing.isEmpty()) return null
        return missing.joinToString(" + ") { it.label }
    }
}
