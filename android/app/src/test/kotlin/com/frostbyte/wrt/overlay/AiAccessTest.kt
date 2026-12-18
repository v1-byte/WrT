package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Logika murni kartu cakupan, tingkat akses, dan rencana AICC. Tidak butuh perangkat. */
class AiAccessTest {
    private fun scopes(type: String, text: String = "", pkg: String = "com.example", settings: Boolean = false, gated: Boolean = false) =
        AiAccess.requiredScopes(type, text, pkg, settings, gated)

    @Test fun scopesPerAction() {
        assertEquals(setOf(AiScope.UNDUHAN), scopes("trash_group"))
        assertEquals(setOf(AiScope.UNDUHAN, AiScope.APK), scopes("install_apk"))
        assertEquals(setOf(AiScope.APK), scopes("list_apps"))
        assertEquals(setOf(AiScope.SISTEM), scopes("device_status"))
        assertEquals(setOf(AiScope.SISTEM), scopes("shell", "getprop ro.build.version.release"))
        assertEquals(emptySet<AiScope>(), scopes("shell", "ls -la"))
        assertEquals(emptySet<AiScope>(), scopes("scroll_down"))
    }

    @Test fun uiOnSystemScreensNeedSettingsOrPlayScope() {
        assertEquals(setOf(AiScope.PENGATURAN), scopes("tap", settings = true))
        assertEquals(setOf(AiScope.APK), scopes("tap", pkg = "com.android.vending", gated = true))
        assertEquals(setOf(AiScope.PENGATURAN), scopes("tap", pkg = "com.android.systemui", gated = true))
    }

    @Test fun missingScopeMessage() {
        assertNull(AiAccess.missingScopeMessage(setOf(AiScope.APK), setOf(AiScope.APK, AiScope.SISTEM)))
        assertEquals("Unduhan", AiAccess.missingScopeMessage(setOf(AiScope.UNDUHAN, AiScope.APK), setOf(AiScope.APK)))
    }

    @Test fun tiers() {
        assertEquals(AiTier.GREEN, AiAccess.tierOf("scan_cleanup", "", false, false))
        assertEquals(AiTier.GREEN, AiAccess.tierOf("shell", "ls -la", false, true))
        assertEquals(AiTier.YELLOW, AiAccess.tierOf("shell", "rm a.txt", false, true))
        assertEquals(AiTier.YELLOW, AiAccess.tierOf("trash_group", "", false, true))
        assertEquals(AiTier.YELLOW, AiAccess.tierOf("tap", "", false, true))
        assertEquals(AiTier.RED, AiAccess.tierOf("tap", "", true, false))
        assertEquals(AiTier.RED, AiAccess.tierOf("delete_photos", "", false, true))
        assertEquals(AiTier.RED, AiAccess.tierOf("install_apk", "", false, true))
        assertEquals(AiTier.GREEN, AiAccess.tierOf("open_settings", "", false, true))
    }

    @Test fun shellWriteDetection() {
        for (c in listOf("rm a", "mv a b", "cp a b", "mkdir d", "touch f")) assertTrue(c, ShellSandbox.isWrite(c))
        for (c in listOf("ls -la", "cat a", "df", "getprop x")) assertFalse(c, ShellSandbox.isWrite(c))
    }

    @Test fun planBlocksStruckAndUnplannedChanges() {
        val steps = listOf(
            PlanStep(1, "Pindai Unduhan", PlanKind.SCAN_DOWNLOADS),
            PlanStep(2, "Pindahkan APK lama", PlanKind.TRASH_FILES),
            PlanStep(3, "Cabut izin", PlanKind.SETTINGS_CHANGE, struck = true),
        )
        val plan = ApprovedPlan(steps, setOf(AiScope.UNDUHAN, AiScope.PENGATURAN))
        assertNull(plan.blockReason(PlanKind.TRASH_FILES))
        assertNotNull(plan.blockReason(PlanKind.SETTINGS_CHANGE))   // dicoret
        assertNotNull(plan.blockReason(PlanKind.DELETE_PHOTOS))     // mengubah tetapi tidak ada di rencana
        assertNull(plan.blockReason(PlanKind.DEVICE_STATUS))        // baca-saja di luar rencana boleh
        assertNull(plan.blockReason(PlanKind.SCREEN))
        assertTrue(plan.promptText().contains("DICORET"))
    }

    @Test fun emptyPlanBlocksNothing() {
        val plan = ApprovedPlan(emptyList(), setOf(AiScope.UNDUHAN))
        assertFalse(plan.hasPlan)
        assertNull(plan.blockReason(PlanKind.DELETE_PHOTOS))
        assertEquals("", plan.promptText())
    }

    @Test fun plannerParsesAndFlagsOutOfScope() {
        val raw = "<think>hmm</think>```json\n" +
            "{\"steps\":[" +
            "{\"title\":\"Baca izin aplikasi X\",\"kind\":\"open_app_info\"}," +
            "{\"title\":\"Cabut izin Y\",\"kind\":\"settings_change\"}," +
            "{\"title\":\"Hapus foto lama\",\"kind\":\"delete_photos\"}," +
            "{\"title\":\"Langkah aneh\",\"kind\":\"zzz\"}]}\n```"
        val steps = AiPlanner.parse(raw, setOf(AiScope.APK, AiScope.PENGATURAN), settingsMode = false)
        assertEquals(4, steps.size)
        // Diurutkan dari risiko terendah, langkah yang tidak tersedia di bawah.
        assertNull(steps[0].blocked)
        assertEquals(AiTier.GREEN, steps[0].tier)
        assertEquals(PlanKind.SCREEN, steps[1].kind)
        assertNull(steps[1].blocked)
        assertNotNull(steps[2].blocked)       // butuh Mode Pengaturan
        assertNotNull(steps[3].blocked)       // Unduhan tidak dicentang
        assertEquals(listOf(1, 2, 3, 4), steps.map { it.n })
    }

    @Test fun planIsOrderedByRiskWithStableRenumbering() {
        val raw = "{\"steps\":[" +
            "{\"title\":\"Pasang APK\",\"kind\":\"install_apk\"}," +
            "{\"title\":\"Pindahkan ke tong\",\"kind\":\"trash_files\"}," +
            "{\"title\":\"Daftar aplikasi\",\"kind\":\"list_apps\"}," +
            "{\"title\":\"Cek status\",\"kind\":\"device_status\"}]}"
        val steps = AiPlanner.parse(raw, AiScope.values().toSet(), settingsMode = true)
        assertEquals(listOf("Daftar aplikasi", "Cek status", "Pindahkan ke tong", "Pasang APK"), steps.map { it.title })
        assertEquals(listOf(1, 2, 3, 4), steps.map { it.n })
        assertEquals(listOf(4), AiAccess.redStepNumbers(steps))
        steps[3].struck = true
        assertEquals(emptyList<Int>(), AiAccess.redStepNumbers(steps))
    }

    @Test fun verifyHintFollowsAvailableMethods() {
        assertEquals("PIN atau sidik jari", AiAccess.verifyHint(bioAvailable = true, pinSet = true))
        assertEquals("sidik jari/kunci layar", AiAccess.verifyHint(true, false))
        assertEquals("PIN", AiAccess.verifyHint(false, true))
        assertNull(AiAccess.verifyHint(false, false))
    }

    @Test fun highlightLabelIsShort() {
        assertEquals("Ketuk Wi-Fi", highlightLabel("Ketuk [4] “Wi-Fi”"))
        assertEquals("Isi Cari", highlightLabel("Isi [2] “Cari” dengan: “kata rahasia”"))
        assertEquals("Ketuk Wi-Fi", highlightLabel("Menunggu izin: Ketuk [4] “Wi-Fi”"))
        assertTrue(highlightLabel("Ketuk [1] “" + "x".repeat(80) + "”").length <= 28)
    }

    @Test fun summaryTextUsesWordsNotOnlyEmoji() {
        val steps = listOf(
            RunStep(1, "Cek status", "🟢", StepState.DONE, "", "Baterai 80%"),
            RunStep(2, "Pindahkan APK", "🟡", StepState.DONE, "", "Dipindah", listOf("apk1")),
            RunStep(3, "Pasang APK", "🔴", StepState.SKIPPED, "", "Dilewati"),
            RunStep(4, "Ketuk Wi-Fi", "", StepState.FAILED, "", "Tidak ditemukan"),
        )
        val text = RunSnapshot(8, 4, steps, emptyList()).asText()
        assertTrue(text.contains("Berhasil: 2 · Gagal: 1 · Dilewati: 1"))
        assertTrue(text.contains("2. Pindahkan APK\n   Berhasil · Ubah + cadangan · Bisa diurungkan"))
        assertTrue(text.contains("3. Pasang APK\n   Dilewati · Sistem"))
        assertTrue(text.contains("4. Ketuk Wi-Fi\n   Gagal"))
        assertEquals("", RunSnapshot(8, 0, emptyList(), emptyList()).asText())
    }

    @Test fun plannerRejectsGarbage() {
        assertTrue(AiPlanner.parse("tidak ada json", setOf(AiScope.APK), false).isEmpty())
        assertTrue(AiPlanner.parse("{\"steps\":[{\"kind\":\"list_apps\"}]}", setOf(AiScope.APK), false).isEmpty())
    }
}
