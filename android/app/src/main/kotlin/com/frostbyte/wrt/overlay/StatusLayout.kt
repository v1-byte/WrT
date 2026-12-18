package com.frostbyte.wrt.overlay

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.view.View

/** Nada warna sebuah nilai status; dipetakan ke palet tema lewat [color]. */
internal enum class Tone { NORMAL, GOOD, WARN, BAD }

/** Aturan warna menurut kondisi: murni, jadi ambangnya bisa diuji. */
internal object StatusTone {
    fun cpu(percent: Int?): Tone = when {
        percent == null -> Tone.NORMAL
        percent >= 85 -> Tone.BAD
        percent >= 60 -> Tone.WARN
        else -> Tone.NORMAL
    }

    /** Hanya untuk Wi-Fi yang online: 1 batang merah, 2 kuning, 3-4 hijau. */
    fun wifi(online: Boolean, link: String, level: Int): Tone = when {
        !online || !link.equals("Wi-Fi", ignoreCase = true) -> Tone.NORMAL
        level == 1 -> Tone.BAD
        level == 2 -> Tone.WARN
        level >= 3 -> Tone.GOOD
        else -> Tone.NORMAL
    }

    fun proxy(active: Boolean): Tone = if (active) Tone.GOOD else Tone.NORMAL

    fun color(t: Tone, p: OverlayTheme.EnginePalette): Int = when (t) {
        Tone.GOOD -> p.good
        Tone.WARN -> p.amber
        Tone.BAD -> p.red
        Tone.NORMAL -> p.primary
    }
}

/** Riwayat [capacity] pembacaan terakhir (satu per detik) untuk grafik mini kecepatan. */
internal class RateHistory(private val capacity: Int = 30) {
    private val buf = LongArray(capacity)
    private var count = 0
    private var head = 0

    val size: Int get() = count

    fun add(v: Long) {
        buf[head] = v.coerceAtLeast(0L)
        head = (head + 1) % capacity
        if (count < capacity) count++
    }

    fun clear() { count = 0; head = 0 }

    /** Terlama -> terbaru. */
    fun values(): LongArray {
        val out = LongArray(count)
        val start = (head - count + capacity) % capacity
        for (i in 0 until count) out[i] = buf[(start + i) % capacity]
        return out
    }

    /**
     * Nilai 0..1 terhadap puncak, dengan batas bawah [floorBps] supaya aliran sangat kecil tidak
     * digambar seolah-olah penuh (derau tampak seperti lonjakan).
     */
    fun normalized(floorBps: Long = 8 * 1024L): FloatArray {
        val v = values()
        val peak = maxOf(floorBps, v.maxOrNull() ?: 0L).toFloat()
        return FloatArray(v.size) { (v[it] / peak).coerceIn(0f, 1f) }
    }
}

/** Bagian kolom yang bisa dilipat. Status lipat disimpan sebagai daftar id dipisah koma. */
internal object Sections {
    const val NET = "net"
    const val WIFI = "wifi"
    const val SERVER = "server"
    const val SYSTEM = "sys"
    const val SPEED = "speed"
    val ALL = listOf(NET, WIFI, SERVER, SPEED, SYSTEM)

    fun parse(csv: String?): Set<String> =
        csv.orEmpty().split(',').map { it.trim() }.filter { it in ALL }.toSet()

    fun isCollapsed(csv: String?, id: String): Boolean = id in parse(csv)

    fun toggle(csv: String?, id: String): String {
        if (id !in ALL) return parse(csv).joinToString(",")
        val s = parse(csv).toMutableSet()
        if (!s.add(id)) s.remove(id)
        return ALL.filter { it in s }.joinToString(",")
    }
}

/** Efek partikel di latar kolom: Mati / Hemat / Penuh, dan batas yang diturunkan darinya. */
internal object ParticleMode {
    const val OFF = "off"
    const val SAVER = "saver"
    const val FULL = "full"
    val MODES = listOf(OFF, SAVER, FULL)

    /** Nilai kosong atau tak dikenal = [FULL], perilaku sebelum pengaturan ini ada. */
    fun normalize(raw: String?): String = if (raw != null && raw in MODES) raw else FULL

    fun label(m: String): String = when (normalize(m)) {
        OFF -> "Mati"
        SAVER -> "Hemat"
        else -> "Penuh"
    }

    fun describe(m: String): String = when (normalize(m)) {
        OFF -> "Tanpa animasi di latar kolom."
        SAVER -> "Partikel lebih sedikit dan lebih pelan; hemat baterai."
        else -> "Atom lengkap: inti, tiga orbit, dan partikel melayang."
    }

    /** Hasil akhir yang dipakai penggambar. [draw] false = tidak menggambar apa pun. */
    data class Profile(
        val draw: Boolean,
        val animated: Boolean,
        val ambient: Int,
        val orbits: Int,
        val frameMs: Long,
    )

    private val NONE = Profile(false, false, 0, 0, 1000L)

    /**
     * @param powerSave penghemat baterai Android menyala: efek mati otomatis (kecuali memang Mati).
     * @param reducedMotion "Hapus animasi" Android: gambar tetap tampil tetapi diam.
     */
    fun profile(mode: String?, powerSave: Boolean, reducedMotion: Boolean): Profile {
        val m = normalize(mode)
        if (m == OFF || powerSave) return NONE
        val base = if (m == SAVER) Profile(true, true, 6, 2, 66L) else Profile(true, true, NeutronMath.AMBIENT, NeutronMath.ORBITS, 33L)
        return if (reducedMotion) base.copy(animated = false) else base
    }
}

/** Grafik mini garis + isi redup dari [RateHistory.normalized]. Dipakai di baris Unduh dan Unggah. */
internal class SparkView(ctx: Context, private var color: Int) : View(ctx) {
    private var data = FloatArray(0)
    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = ctx.resources.displayMetrics.density * 1.4f
        strokeJoin = Paint.Join.ROUND
    }
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    private val path = Path()
    private val fillPath = Path()

    init {
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
    }

    fun setColor(c: Int) { color = c; invalidate() }

    fun setData(v: FloatArray) { data = v; invalidate() }

    override fun onDraw(canvas: Canvas) {
        val n = data.size
        if (n < 2) return
        val w = width.toFloat()
        val h = height.toFloat()
        val pad = line.strokeWidth
        val step = w / (n - 1)
        path.reset(); fillPath.reset()
        for (i in 0 until n) {
            val x = i * step
            val y = h - pad - data[i] * (h - 2 * pad)
            if (i == 0) { path.moveTo(x, y); fillPath.moveTo(x, h); fillPath.lineTo(x, y) }
            else { path.lineTo(x, y); fillPath.lineTo(x, y) }
        }
        fillPath.lineTo(w, h); fillPath.close()
        fill.color = (color and 0x00FFFFFF) or 0x2E000000
        canvas.drawPath(fillPath, fill)
        line.color = color
        canvas.drawPath(path, line)
    }
}
