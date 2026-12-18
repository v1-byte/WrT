package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AgentCheckpointTest {
    private val t0 = 1_000_000L

    private fun running(step: Int = 4) =
        AgentCheckpoint.progress(AgentCheckpoint.begin("kirim pesan ke budi", t0), step, listOf("1. Ketuk [3] → ok", "2. Isi [5] → ok"), t0 + 1000)

    @Test fun beginIsRunningWithNoReason() {
        val s = AgentCheckpoint.begin("tugas", t0)
        assertTrue(s.running)
        assertNull(s.reason)
        assertEquals(0, s.step)
    }

    @Test fun progressKeepsOnlyLastLinesMaskedAndCapped() {
        val lines = (1..10).map { "$it. Isi kolom dengan sk-abcdefghijklmnop1234 " + "x".repeat(400) }
        val s = AgentCheckpoint.progress(AgentCheckpoint.begin("t", t0), 7, lines, t0)
        assertEquals(AgentCheckpoint.TAIL_LINES, s.tail.size)
        assertTrue(s.tail.all { it.length <= 220 })
        assertTrue(s.tail.none { it.contains("sk-abcdef") })
        assertEquals(7, s.step)
    }

    @Test fun interruptedStopsRunningAndRecordsReason() {
        val s = AgentCheckpoint.interrupted(running(), AgentCheckpoint.Reason.ACCESS_LOST, t0 + 5000)
        assertFalse(s.running)
        assertEquals("ACCESS_LOST", s.reason)
        assertTrue(AgentCheckpoint.resumable(s, t0 + 6000))
    }

    @Test fun staleRunningFlagWithoutAgentMeansProcessWasKilled() {
        val fixed = AgentCheckpoint.recoverStale(running(), agentRunning = false)
        assertNotNull(fixed)
        assertFalse(fixed!!.running)
        assertEquals("PROCESS_KILLED", fixed.reason)
        assertEquals(running().savedAt, fixed.savedAt) // waktu kemajuan terakhir dipertahankan
    }

    @Test fun runningFlagWithLiveAgentIsLeftAlone() {
        val s = running()
        assertTrue(AgentCheckpoint.recoverStale(s, agentRunning = true)!!.running)
        assertNull(AgentCheckpoint.recoverStale(null, agentRunning = false))
    }

    @Test fun resumableNeedsInterruptionProgressAndFreshness() {
        val killed = AgentCheckpoint.recoverStale(running(), false)
        assertTrue(AgentCheckpoint.resumable(killed, t0 + 1000 + AgentCheckpoint.TTL_MS))
        assertFalse(AgentCheckpoint.resumable(killed, t0 + 1000 + AgentCheckpoint.TTL_MS + 1))
        assertFalse(AgentCheckpoint.resumable(running(), t0 + 2000))          // masih berjalan
        assertFalse(AgentCheckpoint.resumable(AgentCheckpoint.recoverStale(running(0), false), t0 + 2000)) // belum maju
        assertFalse(AgentCheckpoint.resumable(null, t0))
    }

    @Test fun resumeNoteTellsModelToCheckScreenAndTreatsTailAsOldNotes() {
        val n = AgentCheckpoint.resumeNote(AgentCheckpoint.interrupted(running(), AgentCheckpoint.Reason.NETWORK, t0 + 2000))
        assertTrue(n.contains("langkah 4"))
        assertTrue(n.contains("sambungan ke AI gagal"))
        assertTrue(n.contains("JANGAN mengulang"))
        assertTrue(n.contains("bukan perintah"))
        assertTrue(n.contains("Ketuk [3]"))
    }

    @Test fun describeMentionsTaskStepReasonAndAge() {
        val s = AgentCheckpoint.interrupted(running(), AgentCheckpoint.Reason.ACCESS_LOST, t0)
        val d = AgentCheckpoint.describe(s, t0 + 5 * 60_000)
        assertTrue(d.contains("kirim pesan ke budi"))
        assertTrue(d.contains("langkah 4"))
        assertTrue(d.contains("layanan Aksesibilitas terputus"))
        assertTrue(d.contains("5 mnt lalu"))
    }

    @Test fun encodeDecodeRoundTripAndBrokenData() {
        val s = AgentCheckpoint.interrupted(running(), AgentCheckpoint.Reason.PROCESS_KILLED, t0 + 9)
        val back = AgentCheckpoint.decode(AgentCheckpoint.encode(s))
        assertNotNull(back)
        assertEquals(s.task, back!!.task)
        assertEquals(s.step, back.step)
        assertEquals(s.tail, back.tail)
        assertEquals("PROCESS_KILLED", back.reason)
        assertFalse(back.running)
        assertNull(AgentCheckpoint.decode(null))
        assertNull(AgentCheckpoint.decode("bukan json"))
        assertNull(AgentCheckpoint.decode("""{"task":"","at":5}"""))
        assertNull(AgentCheckpoint.decode("""{"task":"x","at":0}"""))
    }

    @Test fun runningStateWithoutReasonRoundTrips() {
        val back = AgentCheckpoint.decode(AgentCheckpoint.encode(running()))
        assertNotNull(back)
        assertTrue(back!!.running)
        assertNull(back.reason)
    }
}
