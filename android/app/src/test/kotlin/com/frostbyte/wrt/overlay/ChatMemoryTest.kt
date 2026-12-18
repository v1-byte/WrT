package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ChatMemoryTest {
    private fun u(t: String) = "user" to t
    private fun a(t: String) = "assistant" to t

    @Test fun windowKeepsEverythingWhenItFitsAndHasNoDigest() {
        val w = ChatMemory.window(listOf(u("halo"), a("hai"), u("apa kabar")))
        assertEquals(3, w.recent.size)
        assertNull(w.digest)
    }

    @Test fun windowIsBudgetBasedNotCountBased() {
        // 30 pesan pendek muat semua; sebelumnya dipotong ke 12.
        val turns = (1..15).flatMap { listOf(u("tanya $it"), a("jawab $it")) }
        assertEquals(30, ChatMemory.window(turns).recent.size)
    }

    @Test fun oldTurnsOverBudgetBecomeADigestOfQuestions() {
        val big = "x".repeat(1500)
        val turns = listOf(u("pertanyaan lama satu"), a(big), u("pertanyaan lama dua"), a(big), u("baru"), a(big), u("terbaru"))
        val w = ChatMemory.window(turns, budget = 2000)
        assertTrue(w.recent.size < turns.size)
        assertEquals("user", w.recent.first().first)
        assertEquals("terbaru", w.recent.last().second)
        val d = w.digest
        assertNotNull(d)
        assertTrue(d!!.contains("pertanyaan lama satu"))
        assertTrue(d.length <= ChatMemory.DIGEST_MAX)
    }

    @Test fun lastTurnAlwaysSurvivesEvenIfHuge() {
        val w = ChatMemory.window(listOf(u("y".repeat(5000))), budget = 1000)
        assertEquals(1, w.recent.size)
        assertEquals(1000, w.recent[0].second.length)
    }

    @Test fun windowNeverStartsWithAssistant() {
        val w = ChatMemory.window(listOf(a("sisa"), u("tanya"), a("jawab"), u("lagi")))
        assertEquals("user", w.recent.first().first)
    }

    @Test fun emptyHistoryGivesEmptyWindow() {
        val w = ChatMemory.window(emptyList())
        assertTrue(w.recent.isEmpty())
        assertNull(w.digest)
    }

    @Test fun cleanMasksSecretsAndDropsBlanksAndLeadingAssistant() {
        val c = ChatMemory.clean(listOf(a("awal"), u("kunci sk-abcdefghijklmnop1234"), u("  "), a("ok")))
        assertEquals(2, c.size)
        assertEquals("user", c[0].first)
        assertFalse(c[0].second.contains("sk-abcdef"))
    }

    @Test fun cleanCapsTurnCountAndLength() {
        val many = (1..100).map { u("t$it") }
        assertEquals(ChatMemory.MAX_TURNS, ChatMemory.clean(many).size)
        assertEquals(ChatMemory.MAX_TURN_CHARS, ChatMemory.clean(listOf(u("z".repeat(9999))))[0].second.length)
    }

    @Test fun encodeDecodeRoundTrip() {
        val now = 1_000_000_000L
        val back = ChatMemory.decode(ChatMemory.encode(listOf(u("a"), a("b")), now), now + 1000)
        assertEquals(listOf(u("a"), a("b")), back)
    }

    @Test fun conversationInactiveLongerThanTtlIsForgotten() {
        val now = 5_000_000_000L
        val raw = ChatMemory.encode(listOf(u("a"), a("b")), now)
        assertTrue(ChatMemory.decode(raw, now + ChatMemory.TTL_MS - 1).isNotEmpty())
        assertTrue(ChatMemory.decode(raw, now + ChatMemory.TTL_MS + 1).isEmpty())
    }

    @Test fun brokenDataDecodesToEmptyWithoutThrowing() {
        assertTrue(ChatMemory.decode(null, 1L).isEmpty())
        assertTrue(ChatMemory.decode("", 1L).isEmpty())
        assertTrue(ChatMemory.decode("bukan json", 1L).isEmpty())
        assertTrue(ChatMemory.decode("""{"v":1,"at":0,"turns":[]}""", 1L).isEmpty())
        assertTrue(ChatMemory.decode("""{"v":1,"at":5,"turns":[{"r":"system","t":"x"},42]}""", 6L).isEmpty())
    }
}
