package com.frostbyte.wrt.overlay

import android.content.Context

/* Lapis 3: ubah kanal/lebar/daya/mode dan daftar perangkat. Butuh sandi router; hanya kolom yang ada yang disentuh. */

internal data class TuneField(
    val tag: String, val label: String, val current: String,
    val options: List<String>,          // kosong = hanya tampil, tidak bisa diubah
)

internal data class RouterDevice(val name: String, val ip: String, val mac: String)

internal object Tune {
    private const val WIDTH = "WifiBandwidth"

    fun show(tag: String, v: String) = when {
        tag == WifiBoost.CHANNEL && v == "0" -> "Otomatis"
        tag == WIDTH -> "$v MHz"
        tag == WifiBoost.TX_POWER -> "$v%"
        else -> v
    }

    /** 2 = 2,4 GHz, 5 = 5 GHz, null = tidak bisa dipastikan. */
    fun band(xml: String): Int? {
        val ch = HiLinkXml.get(xml, WifiBoost.CHANNEL)?.toIntOrNull() ?: 0
        if (ch in 1..14) return 2
        if (ch > 14) return 5
        val t = HiLinkXml.get(xml, WifiBoost.MODE)?.lowercase()?.split('/') ?: return null
        return if ("b" in t || "g" in t) 2 else if ("a" in t || "ac" in t) 5 else null
    }

    fun fields(xml: String): List<TuneField> {
        val band = band(xml)
        fun field(tag: String, label: String, opts: (String) -> List<String>): TuneField? {
            val cur = HiLinkXml.get(xml, tag)?.takeIf { it.isNotEmpty() } ?: return null
            // Router dua pita punya satu blok per pita: satu nilai akan menimpa keduanya, jadi tidak diubah.
            val o = if (HiLinkXml.count(xml, tag) == 1) opts(cur) else emptyList()
            return TuneField(tag, label, cur, if (o.isEmpty()) o else (o + cur).distinct())
        }
        return listOfNotNull(
            field(WifiBoost.CHANNEL, "Kanal") {
                when (band) {
                    2 -> listOf("0", "1", "6", "11")
                    5 -> listOf("0", "36", "40", "44", "48", "149", "153", "157", "161")
                    else -> listOf("0")
                }
            },
            field(WIDTH, "Lebar kanal") { cur ->
                if (cur !in listOf("20", "40", "80", "160") || band == null) emptyList()
                else if (band == 5) listOf("20", "40", "80") else listOf("20", "40")
            },
            field(WifiBoost.TX_POWER, "Daya") { if (it.toIntOrNull() == null) emptyList() else listOf("25", "50", "75", "100") },
            field(WifiBoost.MODE, "Mode") { cur ->
                if (!Regex("(a|b|g|n|ac)(/(a|b|g|n|ac))*").matches(cur)) emptyList()
                else when (band) { 2 -> listOf("b/g/n", "b/g", "n"); 5 -> listOf("a/n/ac", "a/n"); else -> emptyList() }
            },
        )
    }

    /** Hanya pilihan yang masih sah terhadap jawaban router terbaru. */
    fun changes(xml: String, picks: Map<String, String>): List<WifiChange> =
        fields(xml).mapNotNull { f ->
            val to = picks[f.tag]
            if (to == null || to == f.current || to !in f.options) null else WifiChange(f.tag, f.current, to)
        }

    fun describe(c: List<WifiChange>, labels: Map<String, String>) =
        c.joinToString("; ") { "${labels[it.tag] ?: it.tag} ${show(it.tag, it.from)} → ${show(it.tag, it.to)}" }

    val LABELS = mapOf(WifiBoost.CHANNEL to "kanal", WIDTH to "lebar", WifiBoost.TX_POWER to "daya", WifiBoost.MODE to "mode")

    private fun unescape(s: String) =
        s.replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"").replace("&apos;", "'").replace("&amp;", "&")

    /** Null = jawaban bukan daftar perangkat. */
    fun devices(xml: String): List<RouterDevice>? {
        if (!xml.contains("<Hosts", ignoreCase = true)) return null
        return Regex("<Host>(.*?)</Host>", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE))
            .findAll(xml).map { it.groupValues[1] }
            .filter { HiLinkXml.get(it, "Active") != "0" }
            .map { h ->
                RouterDevice(
                    unescape(HiLinkXml.get(h, "HostName").orEmpty()).ifEmpty { "Tanpa nama" },
                    HiLinkXml.get(h, "IpAddress").orEmpty().split(';', ',').map { it.trim() }
                        .firstOrNull { '.' in it } ?: "—",
                    HiLinkXml.get(h, "MacAddress").orEmpty(),
                )
            }
            .sortedBy { d -> d.ip.substringAfterLast('.').toIntOrNull() ?: 999 }
            .toList()
    }
}
