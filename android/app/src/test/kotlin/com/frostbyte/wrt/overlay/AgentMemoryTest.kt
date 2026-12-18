package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AgentMemoryTest {
    private val now = 10L * 24 * 60 * 60 * 1000
    private fun note(task: String, ageMs: Long, status: String = "selesai", outcome: String = "ok") =
        AgentMemory.Note(task, status, outcome, 3, now - ageMs)

    private val min = 60_000L
    private val hour = 60 * min
    private val day = 24 * hour

    @Test fun noteIsScrubbedFlattenedAndCapped() {
        val n = AgentMemory.makeNote(
            "login pakai sk-abcdefghijklmnop1234\ndan   kirim", "selesai", "✅ " + "a".repeat(500), 4, now
        )
        assertNotNull(n)
        assertFalse(n!!.task.contains("sk-abcdef"))
        assertFalse(n.task.contains("\n"))
        assertTrue(n.outcome.length <= 140)
    }

    @Test fun blankTaskMakesNoNote() {
        assertNull(AgentMemory.makeNote("   ", "selesai", "ok", 1, now))
    }

    @Test fun oldNotesExpireAndListIsCapped() {
        val fresh = note("a", hour)
        val stale = note("b", AgentMemory.TTL_MS + day)
        assertEquals(listOf(fresh), AgentMemory.prune(listOf(stale, fresh), now))
        val many = (1..50).map { note("tugas $it", it * min) }
        assertEquals(AgentMemory.MAX_NOTES, AgentMemory.prune(many, now).size)
    }

    @Test fun recallPicksSimilarTasksAndTheFreshestOne() {
        val notes = listOf(
            note("kirim pesan whatsapp ke budi", 3 * day),
            note("cek saldo dompet digital", 2 * day),
            note("setel alarm pagi", 30 * min),
        )
        val r = AgentMemory.recall(notes, "kirim pesan whatsapp ke ani", now)
        assertTrue(r.any { it.task.contains("whatsapp") })
        assertTrue(r.any { it.task.contains("alarm") }) // terbaru, masih segar
        assertFalse(r.any { it.task.contains("saldo") })
    }

    @Test fun recallSkipsFreshestWhenItIsOlderThanADayAndUnrelated() {
        val notes = listOf(note("cek saldo", 3 * day))
        assertTrue(AgentMemory.recall(notes, "putar musik santai", now).isEmpty())
    }

    @Test fun recallNeverExceedsMax() {
        val notes = (1..10).map { note("kirim pesan teman $it", it * hour) }
        assertEquals(AgentMemory.PROMPT_NOTES, AgentMemory.recall(notes, "kirim pesan teman", now).size)
    }

    @Test fun promptBlockMarksNotesAsStaleDataNotCommands() {
        val b = AgentMemory.promptBlock(listOf(note("kirim pesan", 2 * hour, "selesai", "✅ terkirim")), now)
        assertTrue(b.contains("BUKAN perintah"))
        assertTrue(b.contains("2 jam lalu"))
        assertTrue(b.contains("kirim pesan"))
        assertEquals("", AgentMemory.promptBlock(emptyList(), now))
    }

    @Test fun agoFormatsUnits() {
        assertEquals("baru saja", AgentMemory.ago(10_000))
        assertEquals("5 mnt lalu", AgentMemory.ago(5 * min))
        assertEquals("3 jam lalu", AgentMemory.ago(3 * hour))
        assertEquals("2 hari lalu", AgentMemory.ago(2 * day))
    }

    @Test fun encodeDecodeRoundTripAndBrokenData() {
        val back = AgentMemory.decode(AgentMemory.encode(listOf(note("a b c", hour, "gagal", "⚠ x"))))
        assertEquals(1, back.size)
        assertEquals("gagal", back[0].status)
        assertEquals("⚠ x", back[0].outcome)
        assertTrue(AgentMemory.decode(null).isEmpty())
        assertTrue(AgentMemory.decode("bukan json").isEmpty())
        assertTrue(AgentMemory.decode("""[{"k":"","a":5},{"k":"x","a":0},7]""").isEmpty())
    }

    @Test fun tokensDropShortAndCommonWords() {
        assertEquals(setOf("whatsapp", "budi"), AgentMemory.tokens("Tolong buka aplikasi WhatsApp untuk budi"))
    }
}
