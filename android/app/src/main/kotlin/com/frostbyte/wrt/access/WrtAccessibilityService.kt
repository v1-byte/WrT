package com.frostbyte.wrt.access

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.graphics.Rect
import android.os.Bundle
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.net.Uri
import android.provider.Settings
import android.view.KeyEvent
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.BatteryManager
import android.media.AudioManager
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import com.frostbyte.wrt.overlay.AccessHealth
import com.frostbyte.wrt.overlay.AiPrefs
import com.frostbyte.wrt.overlay.AgentControl
import com.frostbyte.wrt.overlay.ScreenRedactor

/** Hasil baca layar: aplikasi di depan, alamat (bila peramban), judul, dan teks terlihat. */
data class ScreenSnapshot(
    val pkg: String,
    val label: String,
    val url: String?,
    val title: String?,
    val text: String,
    /** true bila teks layar dipotong (terlalu panjang / terlalu banyak elemen). */
    val truncated: Boolean = false,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "pkg" to pkg, "label" to label, "url" to url, "title" to title, "text" to text,
        "truncated" to truncated,
    )
}

/** Layar untuk Mode Agen: daftar bernomor + label tiap nomor (untuk konfirmasi ke pengguna). */
data class AgentScreen(
    val pkg: String,
    val label: String,
    val url: String?,
    val text: String,
    val labels: Map<Int, String>,
    val blocked: Boolean = false,
    /** true bila layar kurang terbaca sebagai teks (game/canvas/WebView, atau tombol tanpa label). */
    val visualHint: Boolean = false,
    /** true bila ada kolom kata sandi di layar: tangkapan layar TIDAK boleh dikirim. */
    val hasPassword: Boolean = false,
) {
    /** Sidik jari isi layar; dipakai agen untuk tahu apakah sebuah aksi mengubah layar. */
    val signature: Int get() = (pkg + "|" + text).hashCode()
}

/**
 * Layanan aksesibilitas yang diaktifkan sendiri oleh pengguna di Pengaturan.
 * Dipakai AI melayang untuk "melihat" aplikasi/situs yang sedang terbuka.
 *
 * Aturan privasi:
 *  - Baca hanya ketika panel AI meminta (capture()), tidak memantau terus-menerus.
 *  - Kolom kata sandi dan semua kolom isian (EditText) dilewati, kecuali bilah alamat peramban.
 *  - Berhenti total bila saklar AI dimatikan.
 */
class WrtAccessibilityService : AccessibilityService() {

    override fun onServiceConnected() {
        super.onServiceConnected()
        markConnected(this)
        // Kapsul "WRT" di tepi layar adalah tombol pintasan Aksesibilitas bawaan Android, bukan overlay WRT.
        // Bila izin WRITE_SECURE_SETTINGS sudah diberikan (lewat adb), buang diam-diam; bila belum, tidak berbuat apa-apa.
        removeFloatingShortcut(this)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // Sengaja kosong: pembacaan dilakukan on-demand lewat capture().
    }

    override fun onInterrupt() {}

    override fun onUnbind(intent: Intent?): Boolean {
        markLost(this)
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        markLost(this)
        super.onDestroy()
    }

    private class Walk {
        var count = 0
        var last = ""
        var url: String? = null
        var editableCandidate: String? = null
        var truncated = false
    }

    /**
     * Baca jendela aplikasi paling atas selain WRT sendiri dan keyboard.
     * Mengembalikan null bila AI mati, layar tidak terbaca, atau hanya ada WRT.
     */
    fun capture(): ScreenSnapshot? {
        if (!AiPrefs.enabled(this) || !AiPrefs.readScreen(this)) return null
        val wins = try {
            windows
        } catch (_: Exception) {
            emptyList<AccessibilityWindowInfo>()
        }
        val candidates = wins
            .filter { it.type == AccessibilityWindowInfo.TYPE_APPLICATION }
            .sortedByDescending { it.layer }
        for (w in candidates) {
            val root = w.root ?: continue
            val pkg = root.packageName?.toString() ?: continue
            if (pkg == packageName) continue
            val walk = Walk()
            val sb = StringBuilder()
            collect(root, sb, walk, 0)
            val text = sb.toString().trim()
            val url = walk.url ?: walk.editableCandidate
            if (text.isEmpty() && url == null) continue
            val title = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                w.title?.toString()?.takeIf { it.isNotBlank() }
            } else {
                null
            }
            return ScreenSnapshot(
                pkg, labelOf(pkg), url, title?.let { ScreenRedactor.redact(it) },
                ScreenRedactor.redactScreen(text), walk.truncated,
            )
        }
        return null
    }


    // ------------------------------------------------------------------
    // Mode Agen: AI mengetuk / mengetik / menggulir atas izin pengguna.
    // Hanya dipanggil dari AiAgent setelah pengguna menyalakan Mode Agen
    // dan menyetujui langkahnya. Tidak pernah menyentuh WRT sendiri, kolom
    // kata sandi, pengaturan sistem, atau pemasang aplikasi.
    // ------------------------------------------------------------------

    private class AgentWalk {
        val lines = ArrayList<String>()
        val labels = HashMap<Int, String>()
        var count = 0
        var chars = 0
        var next = 0
        var url: String? = null
        var last = ""
        var visual = false
        var unlabeled = 0
        var password = false
    }

    private val refs = HashMap<Int, AccessibilityNodeInfo>()

    @Suppress("DEPRECATION")
    private fun clearRefs() {
        for (n in refs.values) try { n.recycle() } catch (_: Exception) {}
        refs.clear()
    }

    fun captureAgentScreen(): AgentScreen? {
        if (!AiPrefs.enabled(this) || !AiPrefs.readScreen(this) || !AiPrefs.agent(this)) return null
        if (isKeyguardLocked()) {
            return AgentScreen(
                "com.android.systemui", "Layar kunci", null,
                "Layar terkunci. AI tidak mengoperasikan layar kunci; minta pengguna membukanya dulu.",
                emptyMap(), blocked = true
            )
        }
        clearRefs()
        val wins = try { windows } catch (_: Exception) { emptyList<AccessibilityWindowInfo>() }
        val candidates = wins
            .filter { it.type == AccessibilityWindowInfo.TYPE_APPLICATION }
            .sortedByDescending { it.layer }
        for (w in candidates) {
            val root = w.root ?: continue
            val pkg = root.packageName?.toString() ?: continue
            // WRT sendiri boleh dioperasikan AI: setiap langkah di layar ini
            // selalu meminta izin pengguna (lihat AiAgent). Panel melayang
            // adalah TYPE_APPLICATION_OVERLAY dan sudah tersaring di atas.
            if (isBlockedPkg(pkg)) {
                return AgentScreen(
                    pkg, labelOf(pkg), null,
                    "Layar ini (pengaturan sistem / pemasang aplikasi / izin) tidak boleh dioperasikan AI. " +
                        "Minta pengguna melakukannya sendiri.",
                    emptyMap(), blocked = true
                )
            }
            val walk = AgentWalk()
            walkAgent(root, walk, 0)
            if (walk.lines.isEmpty() && walk.url == null && !walk.visual) continue
            val few = walk.labels.size < 3
            val text = if (walk.lines.isEmpty())
                "(tidak ada elemen yang terbaca: kemungkinan game, canvas, atau WebView kustom)"
            else ScreenRedactor.redactScreen(walk.lines.joinToString("\n"))
            return AgentScreen(
                pkg, labelOf(pkg), walk.url, text, walk.labels,
                visualHint = few || walk.unlabeled >= 2 || (walk.visual && walk.labels.size < 6),
                hasPassword = walk.password,
            )
        }
        return null
    }

    private fun nodeLabel(n: AccessibilityNodeInfo, depth: Int = 0): String {
        val raw = n.text?.toString()?.trim().orEmpty()
        if (raw.isNotEmpty()) return raw
        val desc = n.contentDescription?.toString()?.trim().orEmpty()
        if (desc.isNotEmpty()) return desc
        if (depth >= 3) return ""
        val sb = StringBuilder()
        for (i in 0 until n.childCount) {
            val c = n.getChild(i) ?: continue
            if (!c.isPassword && !c.isEditable) {
                val t = nodeLabel(c, depth + 1)
                if (t.isNotEmpty()) { if (sb.isNotEmpty()) sb.append(' '); sb.append(t) }
            }
            if (sb.length > 80) break
        }
        return sb.toString()
    }

    private fun kindOf(n: AccessibilityNodeInfo): String {
        val c = n.className?.toString().orEmpty()
        return when {
            c.contains("Switch") || c.contains("Toggle") -> "sakelar"
            c.contains("CheckBox") || c.contains("RadioButton") -> "centang"
            c.contains("Button") -> "tombol"
            c.contains("Tab") -> "tab"
            else -> "elemen"
        }
    }

    @Suppress("DEPRECATION")
    private fun walkAgent(node: AccessibilityNodeInfo?, w: AgentWalk, depth: Int) {
        if (node == null || depth > 45) return
        if (w.count >= MAX_NODES || w.lines.size >= MAX_AGENT_LINES || w.chars >= MAX_AGENT_CHARS) return
        w.count++
        if (!node.isVisibleToUser) return
        val id = node.viewIdResourceName ?: ""
        val raw = node.text?.toString()?.trim().orEmpty()
        val cls = node.className?.toString().orEmpty()
        // Permukaan gambar (game/canvas) atau WebView tanpa isi terbaca = kandidat layar visual.
        if (VISUAL_CLASSES.any { cls.contains(it) } || (cls.contains("WebView") && node.childCount == 0)) w.visual = true

        fun add(line: String, label: String): Int {
            w.next++
            refs[w.next] = node
            w.labels[w.next] = ScreenRedactor.redactLabel(label)
            val l = "[${w.next}] ${ScreenRedactor.redact(line)}"
            w.lines.add(l); w.chars += l.length
            return w.next
        }

        if (URL_ID_SUFFIXES.any { id.endsWith(it) } && w.url == null && raw.isNotEmpty() && !node.isPassword) {
            w.url = ScreenRedactor.redactUrl(raw.take(500))
            return
        }
        if (node.isPassword) {
            w.password = true
            add("kolom kata sandi (TIDAK BOLEH diisi AI)", "kata sandi")
            return
        }
        if (node.isEditable) {
            val hint = node.contentDescription?.toString()?.trim().orEmpty().ifEmpty {
                if (Build.VERSION.SDK_INT >= 26) node.hintText?.toString().orEmpty() else ""
            }.take(60)
            // Hanya status kosong/terisi; ISI kolom tidak pernah dibaca (privasi).
            val showingHint = Build.VERSION.SDK_INT >= 26 && node.isShowingHintText
            val filled = !showingHint && !node.text.isNullOrEmpty()
            val state = (if (filled) " (terisi)" else " (kosong)") + (if (node.isFocused) " (fokus)" else "")
            add("kolom isian" + (if (hint.isNotEmpty()) " \"$hint\"" else "") + state, hint.ifEmpty { "kolom isian" })
            return
        }
        if ((node.isClickable || node.isCheckable) && node.isEnabled) {
            val label = nodeLabel(node).take(80)
            if (label.isEmpty()) w.unlabeled++
            val state = if (node.isCheckable) (if (node.isChecked) " (aktif)" else " (mati)") else ""
            add("${kindOf(node)} \"$label\"$state", label.ifEmpty { kindOf(node) })
            return
        }
        if (node.isScrollable) {
            val acts = node.actionList.map { it.id }
            val dn = AccessibilityNodeInfo.ACTION_SCROLL_FORWARD in acts
            val up = AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD in acts
            val dir = when {
                dn && up -> "bisa naik dan turun"
                dn -> "bisa turun, sudah di atas"
                up -> "bisa naik, sudah di bawah"
                else -> "tidak bisa digulir lagi"
            }
            add("area yang bisa digulir ($dir)", "area gulir")
        }
        val label = (if (raw.isNotEmpty()) raw else node.contentDescription?.toString()?.trim().orEmpty()).take(120)
        if (label.isNotEmpty() && label != w.last) {
            val l = "teks: ${ScreenRedactor.redact(label)}"
            w.lines.add(l); w.chars += l.length; w.last = label
        }
        for (i in 0 until node.childCount) {
            val c = node.getChild(i) ?: continue
            walkAgent(c, w, depth + 1)
        }
    }

    private fun live(i: Int): AccessibilityNodeInfo? {
        val n = refs[i] ?: return null
        return try { if (n.refresh()) n else null } catch (_: Exception) { null }
    }

    private fun blocked(n: AccessibilityNodeInfo): Boolean {
        val p = n.packageName?.toString() ?: return true
        return isBlockedPkg(p)
    }

    private fun tapCenter(n: AccessibilityNodeInfo): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return "Tidak bisa mengetuk elemen ini di Android lama."
        val r = Rect(); n.getBoundsInScreen(r)
        if (r.isEmpty) return "Elemen tidak punya area untuk diketuk."
        val p = Path().apply { moveTo(r.exactCenterX(), r.exactCenterY()) }
        val g = GestureDescription.Builder().addStroke(GestureDescription.StrokeDescription(p, 0, 60)).build()
        return if (dispatchGesture(g, null, null)) "Diketuk (koordinat)." else "Gagal mengetuk."
    }

    /** Area elemen [i] di layar, untuk menampilkan penunjuk agen. Null bila elemen sudah hilang. */
    fun agentBounds(i: Int): Rect? {
        val n = live(i) ?: return null
        val r = Rect()
        n.getBoundsInScreen(r)
        return if (r.isEmpty) null else r
    }

    fun agentClick(i: Int): String {
        val n = live(i) ?: return "Elemen [$i] sudah tidak ada. Baca layar lagi."
        if (blocked(n)) return "Ditolak: layar ini tidak boleh dioperasikan AI."
        if (n.isPassword) return "Ditolak: kolom kata sandi."
        var t: AccessibilityNodeInfo? = n
        var d = 0
        while (t != null && d < 5) {
            if (t.isClickable && t.isEnabled && t.performAction(AccessibilityNodeInfo.ACTION_CLICK)) {
                return "Diketuk [$i]."
            }
            t = t.parent; d++
        }
        return tapCenter(n)
    }

    fun agentType(i: Int, text: String): String {
        val n = live(i) ?: return "Elemen [$i] sudah tidak ada. Baca layar lagi."
        if (blocked(n)) return "Ditolak: layar ini tidak boleh dioperasikan AI."
        if (n.isPassword) return "Ditolak: AI tidak boleh mengisi kolom kata sandi."
        if (!n.isEditable) return "[$i] bukan kolom isian."
        n.performAction(AccessibilityNodeInfo.ACTION_FOCUS)
        val b = Bundle().apply {
            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text.take(500))
        }
        return if (n.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, b)) "Mengisi [$i]." else "Gagal mengisi [$i]."
    }

    fun agentScroll(forward: Boolean): String {
        val a = if (forward) AccessibilityNodeInfo.ACTION_SCROLL_FORWARD else AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD
        // Area gulir terbesar yang terlihat (bukan urutan acak HashMap).
        val targets = refs.values
            .filter { it.isScrollable && !blocked(it) }
            .sortedByDescending { n -> val r = Rect(); n.getBoundsInScreen(r); r.width().toLong() * r.height() }
        var sawTarget = false
        for (t in targets) {
            sawTarget = true
            if (t.performAction(a)) return if (forward) "Digulir ke bawah." else "Digulir ke atas."
        }
        // Ada area gulir tetapi tidak bisa lagi = sudah di ujung; jangan memutar gestur sia-sia.
        if (sawTarget) return if (forward) "Sudah di ujung bawah (tidak bisa digulir lagi)." else "Sudah di ujung atas (tidak bisa digulir lagi)."
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return "Tidak ada area yang bisa digulir."
        return swipe(forward = forward, vertical = true)
    }

    /** Geser layar: vertikal (gulir) atau horizontal (carousel/pager). Selalu di area tengah. */
    private fun swipe(forward: Boolean, vertical: Boolean): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return "Tidak bisa menggeser di Android lama."
        val dm = resources.displayMetrics
        val p = Path()
        if (vertical) {
            val x = dm.widthPixels / 2f
            p.moveTo(x, dm.heightPixels * (if (forward) 0.7f else 0.3f))
            p.lineTo(x, dm.heightPixels * (if (forward) 0.3f else 0.7f))
        } else {
            val y = dm.heightPixels / 2f
            // forward = ke kiri (konten berikutnya muncul dari kanan)
            p.moveTo(dm.widthPixels * (if (forward) 0.8f else 0.2f), y)
            p.lineTo(dm.widthPixels * (if (forward) 0.2f else 0.8f), y)
        }
        val g = GestureDescription.Builder().addStroke(GestureDescription.StrokeDescription(p, 0, 280)).build()
        return if (dispatchGesture(g, null, null)) "Digeser." else "Gagal menggeser."
    }


    // ------------------------------------------------------------------
    // Mode Visual (opt-in): tangkapan layar + ketuk berdasarkan koordinat.
    // ------------------------------------------------------------------

    /** Hasil tangkapan layar: [jpegBase64] terisi bila berhasil, kalau tidak [error] berisi alasannya. */
    class Shot(val jpegBase64: String?, val error: String?)

    private val shotExec = java.util.concurrent.Executors.newSingleThreadExecutor()
    @Volatile private var lastShotAt = 0L

    /**
     * Ambil tangkapan layar (JPEG, sisi terpanjang <= 1024 px, base64). BLOKIR: panggil dari thread agen,
     * bukan thread utama. Butuh Android 11+. Layar aman (FLAG_SECURE), layar terkunci, WRT sendiri, dan
     * paket terblokir ditolak oleh sistem atau di sini.
     */
    @Suppress("NewApi")
    fun agentScreenshot(): Shot {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return Shot(null, "Tangkapan layar butuh Android 11+.")
        if (!AiPrefs.vision(this)) return Shot(null, "Mode Visual mati.")
        val front = frontPackage()
        if (front != null && (isBlockedPkg(front) || front == packageName)) {
            return Shot(null, "Layar ini tidak boleh dilihat AI.")
        }
        // Sistem membatasi sekitar 1 tangkapan per detik.
        val wait = 1100L - (System.currentTimeMillis() - lastShotAt)
        if (wait > 0) try { Thread.sleep(wait) } catch (_: InterruptedException) {}
        val latch = java.util.concurrent.CountDownLatch(1)
        val out = arrayOfNulls<Shot>(1)
        try {
            takeScreenshot(
                android.view.Display.DEFAULT_DISPLAY, shotExec,
                object : TakeScreenshotCallback {
                    override fun onSuccess(result: ScreenshotResult) {
                        try {
                            val hb = result.hardwareBuffer
                            val hw = android.graphics.Bitmap.wrapHardwareBuffer(hb, result.colorSpace)
                            if (hw == null) { out[0] = Shot(null, "Tangkapan layar kosong."); hb.close(); return }
                            val bmp = hw.copy(android.graphics.Bitmap.Config.ARGB_8888, false)
                            hw.recycle(); hb.close()
                            val scale = 1024f / maxOf(bmp.width, bmp.height)
                            val small = if (scale < 1f)
                                android.graphics.Bitmap.createScaledBitmap(
                                    bmp, (bmp.width * scale).toInt().coerceAtLeast(1),
                                    (bmp.height * scale).toInt().coerceAtLeast(1), true
                                ) else bmp
                            val bos = java.io.ByteArrayOutputStream()
                            small.compress(android.graphics.Bitmap.CompressFormat.JPEG, 60, bos)
                            if (small !== bmp) small.recycle()
                            bmp.recycle()
                            out[0] = Shot(android.util.Base64.encodeToString(bos.toByteArray(), android.util.Base64.NO_WRAP), null)
                        } catch (e: Exception) {
                            out[0] = Shot(null, "Gagal memproses tangkapan layar.")
                        } finally {
                            latch.countDown()
                        }
                    }

                    override fun onFailure(errorCode: Int) {
                        out[0] = Shot(
                            null,
                            if (errorCode == ERROR_TAKE_SCREENSHOT_SECURE_WINDOW)
                                "Layar ini dilindungi (tidak boleh ditangkap)."
                            else "Tangkapan layar gagal (kode $errorCode)."
                        )
                        latch.countDown()
                    }
                }
            )
            latch.await(4, java.util.concurrent.TimeUnit.SECONDS)
        } catch (e: Exception) {
            return Shot(null, "Tangkapan layar gagal: ${e.javaClass.simpleName}")
        }
        lastShotAt = System.currentTimeMillis()
        return out[0] ?: Shot(null, "Tangkapan layar habis waktu.")
    }

    /** Ukuran layar penuh (px), sama dengan yang ditangkap [agentScreenshot]. */
    @Suppress("NewApi")
    private fun realSize(): Pair<Int, Int> {
        val wm = getSystemService(Context.WINDOW_SERVICE) as android.view.WindowManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val b = wm.currentWindowMetrics.bounds
            return b.width() to b.height()
        }
        val dm = android.util.DisplayMetrics()
        @Suppress("DEPRECATION") wm.defaultDisplay.getRealMetrics(dm)
        return dm.widthPixels to dm.heightPixels
    }

    /** Area kecil di sekitar titik (x,y) pada grid 0..1000, untuk penunjuk agen. */
    fun agentXyRect(x: Int, y: Int): Rect {
        val (w, h) = realSize()
        val cx = (x.coerceIn(0, 1000) * w / 1000f).toInt()
        val cy = (y.coerceIn(0, 1000) * h / 1000f).toInt()
        val r = (minOf(w, h) * 0.04f).toInt().coerceAtLeast(24)
        return Rect(cx - r, cy - r, cx + r, cy + r)
    }

    /** Ketuk titik (x,y) pada grid 0..1000 dari tangkapan layar. Selalu lewat persetujuan pengguna. */
    fun agentTapXY(x: Int, y: Int): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return "Tidak bisa mengetuk titik di Android lama."
        val front = frontPackage()
        if (front != null && isBlockedPkg(front)) return "Ditolak: layar ini tidak boleh dioperasikan AI."
        if (x !in 0..1000 || y !in 0..1000) return "Titik di luar layar."
        val (w, h) = realSize()
        val p = Path().apply { moveTo(x * w / 1000f, y * h / 1000f) }
        val g = GestureDescription.Builder().addStroke(GestureDescription.StrokeDescription(p, 0, 60)).build()
        return if (dispatchGesture(g, null, null)) "Diketuk titik ($x,$y)." else "Gagal mengetuk titik ($x,$y)."
    }

    fun agentSwipe(left: Boolean): String = swipe(forward = left, vertical = false)

    /** Tekan lama elemen [i] (menu konteks, pilih teks, dst.). */
    fun agentLongPress(i: Int): String {
        val n = live(i) ?: return "Elemen [$i] sudah tidak ada. Baca layar lagi."
        if (blocked(n)) return "Ditolak: layar ini tidak boleh dioperasikan AI."
        if (n.isPassword) return "Ditolak: kolom kata sandi."
        var t: AccessibilityNodeInfo? = n
        var d = 0
        while (t != null && d < 5) {
            if (t.isLongClickable && t.isEnabled && t.performAction(AccessibilityNodeInfo.ACTION_LONG_CLICK)) {
                return "Ditekan lama [$i]."
            }
            t = t.parent; d++
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return "Tidak bisa menekan lama di Android lama."
        val r = Rect(); n.getBoundsInScreen(r)
        if (r.isEmpty) return "Elemen tidak punya area untuk ditekan."
        val p = Path().apply { moveTo(r.exactCenterX(), r.exactCenterY()) }
        val g = GestureDescription.Builder().addStroke(GestureDescription.StrokeDescription(p, 0, 700)).build()
        return if (dispatchGesture(g, null, null)) "Ditekan lama (koordinat)." else "Gagal menekan lama."
    }

    /**
     * Kirim/cari dari kolom isian [i] (tombol Enter di keyboard). Dipakai setelah mengisi
     * kolom pencarian supaya AI tidak perlu mencari tombol kecil. Selalu ditanya ke pengguna.
     */
    fun agentSubmit(i: Int): String {
        val n = live(i) ?: return "Elemen [$i] sudah tidak ada. Baca layar lagi."
        if (blocked(n)) return "Ditolak: layar ini tidak boleh dioperasikan AI."
        if (n.isPassword) return "Ditolak: kolom kata sandi."
        if (!n.isEditable) return "[$i] bukan kolom isian."
        n.performAction(AccessibilityNodeInfo.ACTION_FOCUS)
        if (Build.VERSION.SDK_INT >= 30) {
            val ok = n.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_IME_ENTER.id)
            return if (ok) "Enter dikirim dari [$i]." else "Gagal mengirim Enter dari [$i]; ketuk tombol cari/kirim di layar."
        }
        return "Enter tidak didukung di Android ini; ketuk tombol cari/kirim di layar."
    }

    /** Buka tautan http/https di peramban bawaan. Hanya skema web; selalu ditanya ke pengguna. */
    fun agentOpenUrl(url: String): String {
        val u = url.trim()
        val uri = try { Uri.parse(u) } catch (_: Exception) { null }
        val scheme = uri?.scheme?.lowercase()
        if (uri == null || (scheme != "http" && scheme != "https") || uri.host.isNullOrBlank()) {
            return "Ditolak: hanya tautan http/https yang valid."
        }
        return try {
            startActivity(Intent(Intent.ACTION_VIEW, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            "Membuka ${uri.host}."
        } catch (_: Exception) {
            "Gagal membuka tautan."
        }
    }

    /**
     * Status perangkat baca-saja: baterai, jaringan, volume media, waktu. Tidak pernah
     * mengubah apa pun dan tidak pernah butuh persetujuan (tidak ada efek, tidak ada data pribadi).
     */
    fun agentDeviceStatus(): String {
        val sb = StringBuilder()
        try {
            val bi = registerReceiver(null, android.content.IntentFilter(Intent.ACTION_BATTERY_CHANGED))
            val level = bi?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
            val scale = bi?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
            val status = bi?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
            val charging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
                status == BatteryManager.BATTERY_STATUS_FULL
            if (level >= 0 && scale > 0) {
                sb.append("Baterai: ${level * 100 / scale}%").append(if (charging) " (mengisi daya)" else "").append('\n')
            }
        } catch (_: Exception) {}
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val caps = cm.activeNetwork?.let { cm.getNetworkCapabilities(it) }
            val net = when {
                caps == null -> "Tidak ada koneksi internet"
                caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "Wi-Fi"
                caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "Data seluler"
                caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "VPN"
                caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "Ethernet"
                else -> "Terhubung"
            }
            sb.append("Jaringan: $net\n")
        } catch (_: Exception) {}
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val vol = am.getStreamVolume(AudioManager.STREAM_MUSIC)
            val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
            val mode = when (am.ringerMode) {
                AudioManager.RINGER_MODE_SILENT -> "senyap"
                AudioManager.RINGER_MODE_VIBRATE -> "getar"
                else -> "normal"
            }
            sb.append("Volume media: $vol/$max, mode dering: $mode\n")
        } catch (_: Exception) {}
        sb.append("Waktu: ${SimpleDateFormat("EEEE, d MMMM yyyy HH:mm", Locale("id", "ID")).format(Date())}")
        return sb.toString()
    }

    /**
     * Cari aplikasi terpasang menurut kata kunci, untuk membantu AI memastikan nama persis
     * sebelum open_app/app_info. Baca-saja: daftar nama aplikasi (bukan isi aplikasi), maks 8 hasil.
     * Aplikasi WRT dan aplikasi yang BLOCKED_PKGS tetap muncul di daftar (sekadar nama), tetapi
     * open_app/app_info ke sana tetap ditolak seperti biasa.
     */
    fun agentListApps(query: String): String {
        val q = query.trim().lowercase()
        val pm = packageManager
        val list = pm.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0)
        val names = list.map { it.loadLabel(pm).toString() }.distinct().sorted()
        val hits = if (q.isEmpty()) names else names.filter { it.lowercase().contains(q) }
        if (hits.isEmpty()) return "Tidak ada aplikasi terpasang yang cocok dengan \"$query\"."
        return "Aplikasi ditemukan (${hits.size}): " + hits.take(8).joinToString(", ") +
            if (hits.size > 8) ", … (${hits.size - 8} lagi, perjelas kata kunci)" else ""
    }

    /** Paket aplikasi di depan saat ini (selain WRT), untuk menunggu aplikasi tujuan terbuka. */
    fun frontPackage(): String? {
        val wins = try { windows } catch (_: Exception) { return null }
        return wins.filter { it.type == AccessibilityWindowInfo.TYPE_APPLICATION }
            .sortedByDescending { it.layer }
            .firstNotNullOfOrNull { it.root?.packageName?.toString() }
    }

    private var lastVolDown = 0L

    /** Volume Bawah dua kali dalam 0,7 detik saat agen berjalan = hentikan semua agen. Tombol lain diteruskan. */
    override fun onKeyEvent(event: KeyEvent): Boolean {
        if (event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN && event.action == KeyEvent.ACTION_DOWN &&
            event.repeatCount == 0 && AiPrefs.volStop(this) && AgentControl.anyRunning()
        ) {
            val now = event.eventTime
            if (now - lastVolDown in 1..700) {
                lastVolDown = 0L
                AgentControl.stopAll()
                return true
            }
            lastVolDown = now
        }
        return super.onKeyEvent(event)
    }

    fun agentGlobal(name: String): String = when (name) {
        "back" -> if (performGlobalAction(GLOBAL_ACTION_BACK)) "Kembali." else "Gagal kembali."
        "home" -> if (performGlobalAction(GLOBAL_ACTION_HOME)) "Ke layar utama." else "Gagal ke layar utama."
        "notifications" -> if (performGlobalAction(GLOBAL_ACTION_NOTIFICATIONS)) "Panel notifikasi dibuka." else "Gagal membuka panel notifikasi."
        "quick_settings" -> if (performGlobalAction(GLOBAL_ACTION_QUICK_SETTINGS)) "Pengaturan cepat dibuka." else "Gagal membuka pengaturan cepat."
        "recents" -> if (performGlobalAction(GLOBAL_ACTION_RECENTS)) "Aplikasi terbaru dibuka." else "Gagal membuka aplikasi terbaru."
        else -> "Aksi tidak dikenal."
    }

    /**
     * Membuka SATU layar pengaturan Android dari daftar putih. AI hanya
     * membukakan layarnya; layar pengaturan tetap diblokir untuk AI
     * ([BLOCKED_PKGS]), jadi pengguna sendiri yang mengubah nilainya.
     */
    /**
     * Terblokir untuk AI. Pengaturan, izin, dan pemasang hanya terbuka bila pengguna
     * menyalakan Mode Pengaturan ([AiPrefs.agentSettings]); Play Store dan SystemUI
     * tidak pernah terbuka.
     */
    fun isBlockedPkg(pkg: String): Boolean =
        pkg in BLOCKED_PKGS && !(pkg in SETTINGS_PKGS && AiPrefs.agentSettings(this))

    /** Layar pengaturan/izin/pemasang (dioperasikan hanya di Mode Pengaturan). */
    fun isSettingsPkg(pkg: String): Boolean = pkg in SETTINGS_PKGS

    /** Dioperasikan AI hanya dengan persetujuan tiap langkah (Play Store, SystemUI). */
    fun isGatedPkg(pkg: String): Boolean = pkg in GATED_PKGS

    /** Aplikasi bernama [name] termasuk GATED_PKGS: membukanya selalu minta persetujuan dulu. */
    fun isGatedLaunchTarget(name: String): Boolean =
        findLauncher(name)?.activityInfo?.packageName?.let { isGatedPkg(it) } ?: false

    /** Layar kunci aktif: AI tidak boleh menyentuh apa pun di sana. Bila tidak yakin, anggap terkunci. */
    fun isKeyguardLocked(): Boolean = try {
        (getSystemService(Context.KEYGUARD_SERVICE) as? android.app.KeyguardManager)?.isKeyguardLocked == true
    } catch (_: Exception) {
        true
    }


    /**
     * Cari aplikasi peluncur menurut nama: persis > diawali > mengandung > semua kata cocok.
     * Beberapa kecocokan sama baik: pilih nama terpendek (paling mirip). Mengembalikan null bila tidak ada.
     */
    private fun findLauncher(name: String): android.content.pm.ResolveInfo? {
        val q = name.trim().lowercase().replace(Regex("\\s+"), " ")
        if (q.isEmpty()) return null
        val pm = packageManager
        val list = pm.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0)
        fun lbl(r: android.content.pm.ResolveInfo) = r.loadLabel(pm).toString().lowercase()
        list.firstOrNull { lbl(it) == q }?.let { return it }
        val tokens = q.split(' ').filter { it.isNotEmpty() }
        val tiers: List<(android.content.pm.ResolveInfo) -> Boolean> = listOf(
            { r -> lbl(r).startsWith(q) },
            { r -> lbl(r).contains(q) },
            { r -> tokens.all { t -> lbl(r).contains(t) } },
        )
        for (t in tiers) {
            list.filter(t).minByOrNull { lbl(it).length }?.let { return it }
        }
        return null
    }

    fun agentOpenSettings(page: String): String {
        val key = page.trim().lowercase()
        val action = SETTINGS_PAGES[key]
            ?: return "Halaman pengaturan \"$page\" tidak ada di daftar (${SETTINGS_PAGES.keys.joinToString(", ")})."
        return try {
            startActivity(Intent(action).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            "Membuka pengaturan $key. Ubah sendiri di layar itu."
        } catch (e: Exception) {
            "Gagal membuka pengaturan $key."
        }
    }

    /**
     * Membuka halaman info aplikasi (paksa berhenti, izin, hapus, penyimpanan)
     * untuk aplikasi bernama [name]. Hanya membuka halamannya; pengguna sendiri
     * yang menekan tombolnya. Aplikasi WRT dan aplikasi sistem terblokir ditolak.
     */
    fun agentOpenAppInfo(name: String): String {
        if (name.isBlank()) return "Nama aplikasi kosong."
        val pm = packageManager
        val hit = findLauncher(name) ?: return "Aplikasi \"$name\" tidak ditemukan."
        val pkg = hit.activityInfo.packageName
        if (pkg == packageName || isBlockedPkg(pkg)) return "Ditolak: info aplikasi ini tidak boleh dibuka AI."
        return try {
            startActivity(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$pkg"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            "Membuka info aplikasi ${hit.loadLabel(pm)}. Tekan sendiri tombol yang diperlukan."
        } catch (e: Exception) {
            "Gagal membuka info aplikasi."
        }
    }

    fun agentOpenApp(name: String): String {
        if (name.isBlank()) return "Nama aplikasi kosong."
        val pm = packageManager
        val hit = findLauncher(name) ?: return "Aplikasi \"$name\" tidak ditemukan."
        val pkg = hit.activityInfo.packageName
        if (pkg == packageName || isBlockedPkg(pkg)) return "Ditolak: aplikasi ini tidak boleh dibuka AI."
        val li = pm.getLaunchIntentForPackage(pkg) ?: return "Aplikasi tidak bisa dibuka."
        li.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            startActivity(li); "Membuka ${hit.loadLabel(pm)}."
        } catch (e: Exception) {
            "Gagal membuka aplikasi."
        }
    }

    private fun labelOf(pkg: String): String = try {
        val pm = packageManager
        pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
    } catch (_: Exception) {
        pkg
    }

    @Suppress("DEPRECATION")
    private fun collect(node: AccessibilityNodeInfo?, sb: StringBuilder, w: Walk, depth: Int) {
        if (node == null || depth > 45) return
        if (w.count >= MAX_NODES || sb.length >= MAX_CHARS) {
            w.truncated = true // sisa layar tidak terbaca; AI diberi tahu supaya jujur
            return
        }
        w.count++
        if (!node.isVisibleToUser) return
        if (!node.isPassword) {
            val id = node.viewIdResourceName ?: ""
            val raw = node.text?.toString()?.trim().orEmpty()
            val desc = node.contentDescription?.toString()?.trim().orEmpty()
            val isUrlBar = URL_ID_SUFFIXES.any { id.endsWith(it) }
            if (isUrlBar && w.url == null && raw.isNotEmpty()) {
                w.url = ScreenRedactor.redactUrl(raw.take(500))
            } else if (node.isEditable) {
                // Isi kolom ketik tidak dibaca; hanya simpan bila bentuknya alamat web.
                if (w.editableCandidate == null && URL_LIKE.matches(raw)) w.editableCandidate = ScreenRedactor.redactUrl(raw.take(500))
            } else {
                val s = if (raw.isNotEmpty()) raw else desc
                if (s.isNotEmpty() && s != w.last) {
                    if (s.length > MAX_NODE_CHARS) w.truncated = true
                    sb.append(ScreenRedactor.redact(s.take(MAX_NODE_CHARS))).append('\n')
                    w.last = s
                }
            }
        }
        for (i in 0 until node.childCount) {
            val c = node.getChild(i) ?: continue
            collect(c, sb, w, depth + 1)
            c.recycle()
        }
    }

    companion object {
        @Volatile var instance: WrtAccessibilityService? = null

        // Pemantauan sambungan: agen menunggu di sini bila layanan terputus di tengah tugas.
        private val gateLock = java.util.concurrent.locks.ReentrantLock()
        private val gateCond = gateLock.newCondition()
        @Volatile var lastConnectedAt = 0L
            private set
        @Volatile var lastLostAt = 0L
            private set
        @Volatile var lostCount = 0
            private set

        private fun markConnected(s: WrtAccessibilityService) {
            instance = s
            lastConnectedAt = System.currentTimeMillis()
            gateLock.lock()
            try { gateCond.signalAll() } finally { gateLock.unlock() }
        }

        private fun markLost(s: WrtAccessibilityService) {
            if (instance === s) {
                instance = null
                lastLostAt = System.currentTimeMillis()
                lostCount++
            }
        }

        /**
         * Tunggu layanan tersambung (maks [timeoutMs]). Mengembalikan layanannya, atau null bila waktu habis atau
         * [cancelled] menjadi true. Jangan dipanggil di thread utama.
         */
        fun awaitConnected(timeoutMs: Long, cancelled: () -> Boolean): WrtAccessibilityService? {
            val end = System.currentTimeMillis() + timeoutMs
            while (!cancelled()) {
                instance?.let { return it }
                val left = end - System.currentTimeMillis()
                if (left <= 0) break
                gateLock.lock()
                try {
                    if (instance == null) gateCond.await(minOf(left, 500L), java.util.concurrent.TimeUnit.MILLISECONDS)
                } catch (_: InterruptedException) {
                    return null
                } finally {
                    gateLock.unlock()
                }
            }
            return instance
        }

        /** Keadaan layanan: tersambung, terdaftar tetapi terputus, atau belum aktif. */
        fun state(ctx: Context): AccessHealth.State =
            AccessHealth.state(instance != null, listedInSettings(ctx))

        private fun enabledList(ctx: Context): List<String> = try {
            Settings.Secure.getString(ctx.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES)
                .orEmpty().split(':').filter { it.isNotBlank() }
        } catch (_: Exception) {
            emptyList()
        }

        private fun listedInSettings(ctx: Context): Boolean {
            val names = shortcutNames(ctx)
            return enabledList(ctx).any { e -> names.any { it.equals(e, ignoreCase = true) } }
        }

        /** True bila izin WRITE_SECURE_SETTINGS sudah diberikan (lewat adb); tanpa itu layanan tidak bisa dihidupkan ulang dari dalam. */
        fun hasSecureSettings(ctx: Context): Boolean =
            androidx.core.content.ContextCompat.checkSelfPermission(
                ctx, android.Manifest.permission.WRITE_SECURE_SETTINGS
            ) == android.content.pm.PackageManager.PERMISSION_GRANTED

        /**
         * Hidupkan ulang layanan yang terdaftar tetapi terputus: cabut lalu pasang lagi entri WRT sendiri di daftar
         * layanan Aksesibilitas (cara yang sama dengan mematikan lalu menyalakan di Pengaturan). Hanya menyentuh entri
         * WRT yang SUDAH diaktifkan pengguna; tidak pernah mengaktifkan layanan yang belum. Butuh WRITE_SECURE_SETTINGS.
         * Memblokir sebentar: jangan dipanggil di thread utama.
         */
        fun tryRevive(ctx: Context): Boolean {
            if (!hasSecureSettings(ctx)) return false
            return try {
                val names = shortcutNames(ctx)
                val all = enabledList(ctx)
                val others = all.filter { e -> names.none { it.equals(e, ignoreCase = true) } }
                if (others.size == all.size) return false // tidak terdaftar: itu keputusan pengguna
                Settings.Secure.putString(
                    ctx.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES, others.joinToString(":")
                )
                Thread.sleep(500)
                val me = ComponentName(ctx, WrtAccessibilityService::class.java).flattenToString()
                Settings.Secure.putString(
                    ctx.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES, (others + me).joinToString(":")
                )
                true
            } catch (_: Exception) {
                false
            }
        }

        private const val MAX_NODES = 2500
        private const val MAX_CHARS = 7000
        private const val MAX_NODE_CHARS = 1200
        private const val MAX_AGENT_LINES = 160
        private const val MAX_AGENT_CHARS = 7000

        /** Layar yang tidak pernah boleh dioperasikan AI (izin, pemasangan, pengaturan sistem). */
        private val SETTINGS_PKGS = setOf(
            "com.android.settings",
            "com.android.packageinstaller",
            "com.google.android.packageinstaller",
            "com.samsung.android.packageinstaller",
            "com.android.permissioncontroller",
            "com.google.android.permissioncontroller",
        )

        private val BLOCKED_PKGS = setOf(
            "com.android.settings",
            "com.android.packageinstaller",
            "com.google.android.packageinstaller",
            "com.samsung.android.packageinstaller",
            "com.android.permissioncontroller",
            "com.google.android.permissioncontroller",
        )

        /**
         * Layar yang BOLEH dioperasikan AI, tetapi SETIAP langkah di sana menunggu persetujuan
         * pengguna (walau mode otomatis menyala): Play Store (instal/bayar) dan SystemUI
         * (bar notifikasi, panel cepat). Layar kunci ditolak lewat [isKeyguardLocked].
         */
        private val GATED_PKGS = setOf(
            "com.android.vending",
            "com.android.systemui",
        )

        /**
         * Layar pengaturan yang boleh DIBUKAKAN AI (hanya dibuka, bukan dioperasikan).
         * Sengaja tanpa Aksesibilitas, admin perangkat, sumber tak dikenal, dan izin.
         */
        private val SETTINGS_PAGES = mapOf(
            "wifi" to Settings.ACTION_WIFI_SETTINGS,
            "bluetooth" to Settings.ACTION_BLUETOOTH_SETTINGS,
            "layar" to Settings.ACTION_DISPLAY_SETTINGS,
            "suara" to Settings.ACTION_SOUND_SETTINGS,
            "baterai" to Settings.ACTION_BATTERY_SAVER_SETTINGS,
            "lokasi" to Settings.ACTION_LOCATION_SOURCE_SETTINGS,
            "tanggal" to Settings.ACTION_DATE_SETTINGS,
            "bahasa" to Settings.ACTION_LOCALE_SETTINGS,
            "mode_pesawat" to Settings.ACTION_AIRPLANE_MODE_SETTINGS,
            "penyimpanan" to Settings.ACTION_INTERNAL_STORAGE_SETTINGS,
            "daftar_aplikasi" to Settings.ACTION_APPLICATION_SETTINGS,
            // Ditambahkan v1.46: hanya dibuka, tanpa kaitan keamanan/izin.
            "jaringan" to Settings.ACTION_WIRELESS_SETTINGS,
            "nfc" to Settings.ACTION_NFC_SETTINGS,
            "info_perangkat" to Settings.ACTION_DEVICE_INFO_SETTINGS,
        )

        private val URL_LIKE = Regex("^(https?://)?([\\w-]+\\.)+[a-zA-Z]{2,}(:\\d+)?(/\\S*)?$")

        /** Kelas permukaan gambar: game, canvas, pemutar kustom. */
        private val VISUAL_CLASSES = listOf("SurfaceView", "GLSurfaceView", "TextureView", "UnityPlayer", "CanvasView")

        private val URL_ID_SUFFIXES = listOf(
            "url_bar", "url_field", "mozac_browser_toolbar_url_view",
            "location_bar_edit_text", "omnibarTextInput", "toolbar_url",
            "url_text", "address_bar_text", "addressbar_url",
        )

        /** True bila pengguna sudah mengaktifkan layanan ini di Pengaturan Aksesibilitas. */
        fun isEnabled(ctx: Context): Boolean = instance != null || listedInSettings(ctx)

        private const val KEY_BUTTON_TARGETS = "accessibility_button_targets"

        private fun shortcutNames(ctx: Context): Set<String> {
            val cn = ComponentName(ctx, WrtAccessibilityService::class.java)
            return setOf(cn.flattenToString(), cn.flattenToShortString())
        }

        /** True bila WRT terdaftar sebagai tombol pintasan melayang Aksesibilitas (kapsul di tepi layar). */
        fun hasFloatingShortcut(ctx: Context): Boolean = try {
            val cur = Settings.Secure.getString(ctx.contentResolver, KEY_BUTTON_TARGETS).orEmpty()
            cur.split(':').any { it in shortcutNames(ctx) }
        } catch (_: Exception) {
            false
        }

        /**
         * Buang WRT dari daftar tombol pintasan melayang Aksesibilitas. Hanya menyentuh entri WRT sendiri.
         * Butuh izin WRITE_SECURE_SETTINGS (diberikan sekali lewat adb); tanpa itu mengembalikan false dan
         * pengguna harus melepasnya sendiri di Pengaturan Aksesibilitas. Pintasan tombol volume tidak disentuh.
         */
        fun removeFloatingShortcut(ctx: Context): Boolean = try {
            val names = shortcutNames(ctx)
            val parts = Settings.Secure.getString(ctx.contentResolver, KEY_BUTTON_TARGETS).orEmpty()
                .split(':').filter { it.isNotBlank() }
            val kept = parts.filter { it !in names }
            if (kept.size == parts.size) {
                false
            } else {
                Settings.Secure.putString(ctx.contentResolver, KEY_BUTTON_TARGETS, kept.joinToString(":"))
            }
        } catch (_: Exception) {
            false
        }

        fun openSettings(ctx: Context) {
            val i = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                ctx.startActivity(i)
            } catch (_: Exception) {
            }
        }
    }
}
