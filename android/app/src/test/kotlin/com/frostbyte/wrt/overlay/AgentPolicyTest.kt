package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Kebijakan agen yang murni. Kasusnya sama dengan test/agent_stall_test.dart dan test/agent_recovery_test.dart. */
class AgentPolicyTest {
    @Test fun sameActionOnSamePageStalls() {
        assertNotNull(AgentPolicy.detectStall(listOf("gulir", "gulir", "gulir"), listOf(7, 7, 7)))
    }

    @Test fun scrollThatKeepsChangingPageIsNotAStall() {
        assertNull(AgentPolicy.detectStall(listOf("gulir", "gulir", "gulir"), listOf(1, 2, 3)))
    }

    @Test fun twoRepeatsAreNotEnough() {
        assertNull(AgentPolicy.detectStall(listOf("tap", "tap"), listOf(4, 4)))
    }

    @Test fun alternatingBetweenTwoPagesStalls() {
        assertNotNull(AgentPolicy.detectStall(listOf("a", "b", "a", "b", "a", "b"), listOf(1, 2, 1, 2, 1, 2)))
        assertNull(AgentPolicy.detectStall(listOf("a", "b", "a", "b", "a"), listOf(1, 2, 1, 2, 1)))
    }

    @Test fun progressingPagesNeverStall() {
        assertNull(AgentPolicy.detectStall(listOf("a", "b", "c", "d", "e", "f"), listOf(1, 2, 3, 4, 5, 6)))
    }

    @Test fun misalignedListsDoNotThrow() {
        assertNull(AgentPolicy.detectStall(listOf("a", "b", "c"), listOf(1)))
    }

    @Test fun recoveryAllowsExactlyMaxRecoveriesThenStops() {
        val r = AgentPolicy.Recovery()
        val first = r.next("macet", listOf("Ketuk [3]"))
        val second = r.next("macet lagi", listOf("Ketuk [3]"))
        assertNotNull(first)
        assertNotNull(second)
        assertNull(r.next("macet lagi", emptyList()))
        assertEquals(AgentPolicy.MAX_RECOVERIES, r.used)
    }

    @Test fun hintNamesWhatToAvoidAndKeepsTheApprovedPlan() {
        val h = AgentPolicy.recoveryHint("Layar tidak berubah.", listOf("Ketuk [3] “OK”", "Ketuk [3] “OK”", "Gulir ke bawah"), 1)
        assertTrue(h.contains("SUSUN ULANG CARA KERJA"))
        assertTrue(h.contains("JANGAN diulang"))
        assertTrue(h.contains("Rencana yang disetujui pengguna tetap berlaku"))
        // Aksi yang sama hanya disebut sekali.
        assertEquals(1, Regex("Ketuk \\[3\\]").findAll(h).count())
        assertFalse(h.contains("kesempatan terakhir"))
        assertTrue(AgentPolicy.recoveryHint("x", emptyList(), AgentPolicy.MAX_RECOVERIES).contains("kesempatan terakhir"))
    }

    @Test fun limitExtendsOnlyWhileTheTaskStillProgressesAndOnlyOnce() {
        assertTrue(AgentPolicy.canExtend(listOf(true, true, true, false), 0))
        assertTrue(AgentPolicy.canExtend(listOf(false, true, true, true, true), 0))
        assertFalse(AgentPolicy.canExtend(listOf(true, false, false, true), 0))
        assertFalse(AgentPolicy.canExtend(listOf(true, true, true), 0))
        assertFalse(AgentPolicy.canExtend(listOf(true, true, true, true), AgentPolicy.MAX_EXTENSIONS))
    }

    @Test fun proGetsLongerPlanAndLongerExtension() {
        assertEquals(8, AgentPolicy.planStepsFor(false))
        assertEquals(12, AgentPolicy.planStepsFor(true))
        assertEquals(10, AgentPolicy.extensionFor(false))
        assertEquals(20, AgentPolicy.extensionFor(true))
    }

    @Test fun plannerParseHonoursTheCap() {
        val raw = "{\"steps\":[" + (1..12).joinToString(",") { "{\"title\":\"Langkah $it\",\"kind\":\"screen\"}" } + "]}"
        assertEquals(8, AiPlanner.parse(raw, emptySet(), false).size)
        assertEquals(12, AiPlanner.parse(raw, emptySet(), false, maxSteps = 12).size)
    }

    @Test fun runTotalGrowsButNeverShrinks() {
        val r = AgentRun(20) { 0L }
        r.extendTotal(30)
        assertEquals(30, r.snapshot().total)
        r.extendTotal(25)
        assertEquals(30, r.snapshot().total)
    }
}
