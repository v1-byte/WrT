package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Logika murni stepper dan log langsung agen AICC. Tidak butuh perangkat. */
class AgentRunTest {
    private fun run(total: Int = 8) = AgentRun(total) { 0L }

    @Test fun stepGoesFromRunningToDone() {
        val r = run()
        r.begin(1)
        assertEquals(StepState.RUNNING, r.snapshot().stateOf(1))
        r.describe(1, "Ketuk [4] “Wi-Fi”", "🟢")
        r.finish(1, StepState.DONE, "Diketuk [4].")
        val s = r.snapshot()
        assertEquals(StepState.DONE, s.stateOf(1))
        assertEquals("Langkah 1 dari 8", s.headline)
        assertEquals(1, s.lines.size)
        assertTrue(s.lines[0].plain().contains("✅ Berhasil · 1. 🟢 Ketuk [4] “Wi-Fi” → Diketuk [4]."))
    }

    @Test fun oneLinePerActionAndFailureShowsCross() {
        val r = run()
        r.begin(1); r.describe(1, "A"); r.finish(1, StepState.DONE)
        r.begin(2); r.describe(2, "B"); r.finish(2, StepState.FAILED, "Gagal mengisi [3].")
        r.begin(3); r.describe(3, "C")
        val s = r.snapshot()
        assertEquals(3, s.lines.size)
        assertEquals("❌", s.lines[1].icon)
        assertEquals("⏳", s.lines[2].icon)
        assertEquals("✅ 1 berhasil · ❌ 1 gagal · ⏭ 0 dilewati", s.tally)
        assertEquals("Langkah 3 dari 8. Berhasil 1, gagal 1, dilewati 0.", s.spoken)
        assertEquals(3, s.current)
    }

    @Test fun beginTwiceDoesNotDuplicate() {
        val r = run()
        r.begin(1); r.begin(1)
        assertEquals(1, r.snapshot().steps.size)
    }

    @Test fun waitingNoteShowsOnlyWhileRunning() {
        val r = run()
        r.begin(1); r.describe(1, "Hapus")
        r.note(1, "menunggu izin")
        assertTrue(r.snapshot().lines[0].text.contains("menunggu izin"))
        r.finish(1, StepState.SKIPPED, "dilewati")
        assertTrue(!r.snapshot().lines[0].text.contains("menunggu izin"))
        r.note(1, "tidak boleh muncul")
        assertTrue(!r.snapshot().lines[0].text.contains("tidak boleh"))
    }

    @Test fun closeOpenFinishesHangingSteps() {
        val r = run()
        r.begin(1); r.finish(1, StepState.DONE)
        r.begin(2)
        r.closeOpen(StepState.SKIPPED, "dihentikan")
        val s = r.snapshot()
        assertEquals(StepState.DONE, s.stateOf(1))
        assertEquals(StepState.SKIPPED, s.stateOf(2))
        assertNull(s.stateOf(3))
    }

    @Test fun onChangeFiresOnEveryMutation() {
        val r = run()
        var n = 0
        r.onChange = { n++ }
        r.begin(1); r.describe(1, "x"); r.finish(1, StepState.DONE); r.say("selesai")
        assertEquals(4, n)
    }

    @Test fun classifyResults() {
        assertEquals(StepState.DONE, AgentRun.classify("Diketuk [4]."))
        assertEquals(StepState.DONE, AgentRun.classify("Digulir ke bawah."))
        assertEquals(StepState.DONE, AgentRun.classify("Sudah di ujung bawah (tidak bisa digulir lagi)."))
        assertEquals(StepState.FAILED, AgentRun.classify("Gagal mengisi [3]."))
        assertEquals(StepState.FAILED, AgentRun.classify("Ditolak: kolom kata sandi."))
        assertEquals(StepState.FAILED, AgentRun.classify("Elemen [7] sudah tidak ada. Baca layar lagi."))
        assertEquals(StepState.FAILED, AgentRun.classify("Aplikasi \"X\" tidak ditemukan."))
        assertEquals(StepState.FAILED, AgentRun.classify("Diketuk [4].", screenUnchanged = true))
    }

    @Test fun logIsBounded() {
        val r = run(60)
        repeat(500) { r.say("baris $it") }
        assertTrue(r.snapshot().lines.size <= 400)
        assertEquals("baris 499", r.snapshot().lines.last().text)
    }

    @Test fun summaryGroupsChangedSkippedFailed() {
        val r = run()
        r.begin(1); r.describe(1, "Baca", "🟢"); r.finish(1, StepState.DONE, "ok")
        r.begin(2); r.describe(2, "Pindah ke tong", "🟡"); r.finish(2, StepState.DONE, "2 file")
        r.begin(3); r.describe(3, "Hapus foto", "🔴"); r.finish(3, StepState.SKIPPED, "dilewati pengguna")
        r.begin(4); r.describe(4, "Isi", "🟢"); r.finish(4, StepState.FAILED, "Gagal mengisi [3].")
        val s = r.snapshot()
        assertEquals(listOf(2), s.changedSteps.map { it.n })
        assertEquals(1, s.plainDone)
        assertEquals(listOf(3), s.skippedSteps.map { it.n })
        assertEquals(listOf(4), s.failedSteps.map { it.n })
    }

    @Test fun undoBookkeeping() {
        val r = run()
        r.begin(1); r.describe(1, "Pindah", "🟡"); r.finish(1, StepState.DONE, "1 file")
        assertTrue(r.snapshot().undoable.isEmpty())
        r.setUndo(1, listOf("123_a.txt", "124_b.txt"))
        assertEquals(listOf(1), r.snapshot().undoable.map { it.n })
        assertTrue(r.snapshot().lines[0].text.contains("bisa diurungkan"))
        r.markUndone(1, "2 berkas dipulihkan")
        assertTrue(r.snapshot().undoable.isEmpty())
        assertTrue(r.snapshot().lines[0].text.contains("diurungkan"))
        assertTrue(r.snapshot().steps[0].undone)
    }
}
