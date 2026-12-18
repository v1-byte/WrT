package com.frostbyte.wrt.overlay

import android.content.Context
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * Panel "Arah sinyal WiFi" di atas peta EME: kompas radar, keterangan target, dan tombol Mode, Target, Ulang, Tandai.
 * Panel hanya mendengarkan sensor, WiFi, dan GPS selama terbuka ([start] sampai [stop]).
 *
 * Tombol "Tandai di peta" mengirim titik perkiraan sumber sebagai simpul access-point ke peta lewat [onPin].
 */
internal class EmeFinderPanel(
    private val ctx: Context,
    private val pal: OverlayTheme.EnginePalette,
    private val density: Float,
    private val onPin: (JSONObject) -> Unit,
    private val onNote: (String) -> Unit,
) {
    private fun dp(v: Int) = (v * density + 0.5f).toInt()
    private val cyan = 0xFF22D3EE.toInt()

    val view = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(dp(10), dp(6), dp(10), dp(8))
        visibility = View.GONE
    }

    private val compass = EmeCompassView(ctx, density)
    private val title = TextView(ctx).apply {
        textSize = 12.5f
        typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        setTextColor(pal.primary)
        maxLines = 2
        gravity = Gravity.CENTER
    }
    private val direction = TextView(ctx).apply {
        textSize = 15f
        typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
        setTextColor(cyan)
        gravity = Gravity.CENTER
    }
    private val detail = TextView(ctx).apply {
        textSize = 11f
        setTextColor(pal.muted)
        gravity = Gravity.CENTER
        maxLines = 5
    }
    private val position = TextView(ctx).apply {
        textSize = 11f
        setTextColor(pal.primary)
        gravity = Gravity.CENTER
        maxLines = 2
    }
    private lateinit var modeBtn: TextView
    private lateinit var pinBtn: TextView

    private var finder: WifiDirectionFinder? = null
    private var last: WifiDirectionFinder.State? = null
    private var lastPin: EmeDirection.Source? = null

    init {
        val mp = ViewGroup.LayoutParams.MATCH_PARENT
        val wc = ViewGroup.LayoutParams.WRAP_CONTENT
        view.addView(title, LinearLayout.LayoutParams(mp, wc))
        view.addView(compass, LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(4) })
        view.addView(direction, LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(2) })
        view.addView(detail, LinearLayout.LayoutParams(mp, wc))
        view.addView(position, LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(2) })
        compass.setColors(pal.primary, pal.muted, pal.pillStroke)

        modeBtn = pill("Mode: Putar 360°", "Ganti mode: Putar di tempat atau Jalan dengan GPS") { toggleMode() }
        val targetBtn = pill("Target ⟳", "Ganti WiFi yang dilacak") { finder?.nextTarget() }
        val resetBtn = pill("Ulang", "Hapus sampel dan mulai lagi") { finder?.reset() }
        pinBtn = pill("📍 Tandai", "Tandai perkiraan posisi sinyal di peta") { pin() }
        view.addView(row(modeBtn, targetBtn), LinearLayout.LayoutParams(mp, wc).apply { topMargin = dp(6) })
        view.addView(row(resetBtn, pinBtn), LinearLayout.LayoutParams(mp, wc))
    }

    private fun pill(label: String, desc: String, onClick: () -> Unit) = TextView(ctx).apply {
        text = label
        textSize = 11.5f
        maxLines = 1
        typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        gravity = Gravity.CENTER
        minHeight = dp(44)
        setPadding(dp(6), 0, dp(6), 0)
        setTextColor(pal.primary)
        contentDescription = desc
        background = GradientDrawable().apply {
            cornerRadius = dp(14).toFloat()
            setColor(pal.pillFill)
            setStroke(dp(1), pal.pillStroke)
        }
        isClickable = true
        setOnClickListener { onClick() }
    }

    private fun row(vararg v: TextView) = LinearLayout(ctx).apply {
        orientation = LinearLayout.HORIZONTAL
        for ((i, t) in v.withIndex()) {
            addView(t, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                setMargins(if (i == 0) 0 else dp(6), dp(4), 0, 0)
            })
        }
    }

    val isOpen: Boolean get() = view.visibility == View.VISIBLE

    /** Buka panel dan mulai mendengarkan. False bila tidak bisa mulai (alasan sudah dikirim lewat [onNote]). */
    fun start(): Boolean {
        val f = WifiDirectionFinder(ctx, onState = { s -> view.post { render(s) } }, onNote = onNote)
        if (!f.start()) return false
        finder = f
        view.visibility = View.VISIBLE
        refreshModeLabel()
        return true
    }

    fun stop() {
        finder?.stop()
        finder = null
        last = null
        lastPin = null
        view.visibility = View.GONE
    }

    private fun toggleMode() {
        val f = finder ?: return
        f.setMode(if (f.mode == WifiDirectionFinder.Mode.SWEEP) WifiDirectionFinder.Mode.WALK else WifiDirectionFinder.Mode.SWEEP)
        refreshModeLabel()
    }

    private fun refreshModeLabel() {
        val sweep = finder?.mode != WifiDirectionFinder.Mode.WALK
        modeBtn.text = if (sweep) "Mode: Putar 360°" else "Mode: Jalan (GPS)"
    }

    /** Titik sumber yang sedang ditampilkan: dari mode Jalan, atau dari sapuan + jarak kasar bila GPS ada. */
    private fun currentSource(s: WifiDirectionFinder.State): EmeDirection.Source? {
        if (s.mode == WifiDirectionFinder.Mode.WALK) return s.source
        val sw = s.sweep ?: return null
        val la = s.myLat ?: return null
        val lo = s.myLon ?: return null
        val t = s.target ?: return null
        return EmeDirection.sourceFromSweep(sw, la, lo, t.rssi)
    }

    private fun render(s: WifiDirectionFinder.State) {
        if (!isOpen) return
        last = s
        val t = s.target
        title.text = if (t == null) "Belum ada WiFi terdeteksi" else
            "${t.ssid.ifBlank { "(tersembunyi)" }} · ${t.rssi} dBm · ${band(t.freqMhz)}" +
                (if (t.connected) " · tersambung" else "")

        val src = currentSource(s)
        var bearing: Double? = null
        var conf = EmeDirection.Confidence.NONE
        if (s.mode == WifiDirectionFinder.Mode.SWEEP) {
            bearing = s.sweep?.bearingDeg
            conf = s.sweep?.confidence ?: EmeDirection.Confidence.NONE
        } else if (src != null && s.myLat != null && s.myLon != null) {
            bearing = EmeDirection.bearingDeg(s.myLat, s.myLon, src.lat, src.lon)
            conf = src.confidence
        }
        compass.update(s.headingDeg, bearing, s.sweep?.binDbm.takeIf { s.mode == WifiDirectionFinder.Mode.SWEEP }, conf == EmeDirection.Confidence.MEDIUM)

        direction.text = when {
            !s.sensorOk -> "Kompas belum membaca…"
            bearing == null -> "Arah belum diketahui"
            else -> {
                val b = bearing
                val rel = s.headingDeg?.let { EmeDirection.diff180(b, it) }
                "${Math.round(b)}° ${EmeDirection.compassName(b)}" +
                    (rel?.let { " · " + relativeText(it) } ?: "")
            }
        }

        val dist = when {
            s.mode == WifiDirectionFinder.Mode.WALK && src != null && s.myLat != null && s.myLon != null ->
                EmeDirection.distanceM(s.myLat, s.myLon, src.lat, src.lon)
            t != null -> EmeDirection.roughDistanceM(t.rssi)
            else -> null
        }
        val noteText = if (s.mode == WifiDirectionFinder.Mode.SWEEP) s.sweep?.note else s.sourceNote
        detail.text = buildString {
            if (dist != null) append("Jarak ${EmeDirection.distanceLabel(dist)} · ")
            append("keyakinan ${conf.label}")
            if (!s.trueNorth) append(" · utara magnetik")
            if (noteText != null) append("\n").append(noteText)
        }

        position.text = if (src != null) {
            String.format(Locale.US, "Titik sumber: %.5f, %.5f (±%d m)", src.lat, src.lon, Math.round(src.radiusM))
        } else if (s.mode == WifiDirectionFinder.Mode.SWEEP && s.myLat == null) {
            "Titik posisi butuh GPS. Arah tetap bisa dipakai tanpa GPS."
        } else ""
        pinBtn.alpha = if (src != null) 1f else 0.4f
    }

    private fun relativeText(rel: Double): String {
        val a = Math.abs(rel)
        return when {
            a <= 15 -> "lurus di depan"
            a >= 165 -> "di belakang"
            rel > 0 -> "putar ${Math.round(a)}° ke kanan"
            else -> "putar ${Math.round(a)}° ke kiri"
        }
    }

    private fun band(mhz: Int) = when {
        mhz in 2400..2500 -> "2,4 GHz"
        mhz in 4900..5900 -> "5 GHz"
        mhz in 5925..7125 -> "6 GHz"
        else -> "$mhz MHz"
    }

    private fun pin() {
        val s = last ?: return
        val src = currentSource(s)
        val t = s.target
        if (src == null || t == null) {
            onNote("Belum ada perkiraan posisi. Putar badan penuh (mode Putar, butuh GPS) atau berjalan berkelok (mode Jalan).")
            return
        }
        lastPin = src
        val iso = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US)
            .apply { timeZone = TimeZone.getTimeZone("UTC") }.format(Date())
        onPin(EmeDirection.sourceNode(t.bssid, t.ssid, t.freqMhz, t.rssi, src, iso))
    }
}
