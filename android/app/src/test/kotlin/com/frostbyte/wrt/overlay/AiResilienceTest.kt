package com.frostbyte.wrt.overlay

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Pemulihan model, penyusun stream, dan kebijakan retry. Tanpa perangkat dan tanpa jaringan. */
class AiResilienceTest {
    // ---- ModelResolver ----
    @Test fun keepsWantedModelWhenStillListed() {
        assertEquals("gemini-3.8-flash", ModelResolver.pick("gemini-3.8-flash", listOf("models/gemini-3.8-flash", "models/gemini-9-pro")))
    }

    @Test fun picksNewestStableInSameFamily() {
        val list = listOf(
            "models/gemini-2.5-pro", "models/gemini-3.5-flash", "models/gemini-3.5-flash-preview-05-20",
            "models/gemini-4.0-flash-preview", "models/text-embedding-004", "models/gemini-3.5-flash-image",
        )
        assertEquals("gemini-3.5-flash", ModelResolver.pick("gemini-3.8-flash", list))
    }

    @Test fun familyIgnoresVendorPrefixAndVersions() {
        assertEquals(listOf("glm", "flash"), ModelResolver.family("z-ai/glm-5.3-flash").filter { it != "ai" })
        val list = listOf("z-ai/glm-5.1-flash", "z-ai/glm-5.2-flash", "z-ai/glm-5.2", "meta/llama-3.1-8b")
        assertEquals("z-ai/glm-5.2-flash", ModelResolver.pick("z-ai/glm-5.3-flash", list))
    }

    @Test fun fallsBackToCheapFamilyThenAnyChat() {
        assertEquals("gpt-5-mini", ModelResolver.pick("gpt-4o-mini-x", listOf("whisper-1", "gpt-5-mini", "gpt-5", "text-embedding-3-small")).let { it })
        assertEquals("zeta-large", ModelResolver.pick("unknown-thing", listOf("zeta-large", "tts-1")))
    }

    @Test fun noChatCandidateGivesNull() {
        assertNull(ModelResolver.pick("x", listOf("text-embedding-3", "whisper-large", "tts-1")))
        assertNull(ModelResolver.pick("x", emptyList()))
    }

    @Test fun datedIdsLoseToStableOnes() {
        val list = listOf("gpt-5-mini-2026-01-01", "gpt-5-mini")
        assertEquals("gpt-5-mini", ModelResolver.pick("gpt-4o-mini", list))
    }

    @Test fun parseListAndUrls() {
        assertEquals(listOf("a", "b"), ModelResolver.parseList("""{"data":[{"id":"a"},{"id":"b"},{"x":1}]}"""))
        assertTrue(ModelResolver.parseList("bukan json").isEmpty())
        assertEquals("https://api.groq.com/openai/v1/models", ModelResolver.listUrl("https://api.groq.com/openai/v1/chat/completions"))
        assertEquals("https://w.example/v1/models", ModelResolver.listUrl("https://w.example/v1/chat/completions?x=1"))
    }

    // ---- SseAccumulator ----
    @Test fun accumulatesTextDeltas() {
        val a = SseAccumulator()
        a.feed("""data: {"choices":[{"delta":{"content":"Ha"}}]}""")
        a.feed(": keepalive")
        a.feed("""data: {"choices":[{"delta":{"content":"lo"},"finish_reason":"stop"}]}""")
        a.feed("data: [DONE]")
        assertEquals("Halo", a.text())
        assertEquals("stop", a.finishReason)
        assertEquals("Halo", a.message().getString("content"))
    }

    @Test fun accumulatesToolCallArgumentsAcrossChunks() {
        val a = SseAccumulator()
        a.feed("""data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"c1","function":{"name":"act","arguments":""}}]}}]}""")
        a.feed("""data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"{\"action\":\"ta"}}]}}]}""")
        a.feed("""data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"p\",\"id\":4}"}}]}}]}""")
        val o = AgentReply.parse(AgentReply.extract(a.message())).action!!
        assertEquals("tap", o.getString("action"))
        assertEquals(4, o.getInt("id"))
    }

    @Test fun toolCallWithoutIndexAndSingleChunk() {
        val a = SseAccumulator()
        a.feed("""data: {"choices":[{"delta":{"tool_calls":[{"id":"x","function":{"name":"act","arguments":"{\"action\":\"back\"}"}}]}}]}""")
        assertEquals("back", AgentReply.parse(AgentReply.extract(a.message())).action!!.getString("action"))
    }

    @Test fun errorAndGarbageLines() {
        val a = SseAccumulator()
        a.feed("data: {rusak")
        a.feed("""data: {"error":{"message":"kuota habis"}}""")
        assertEquals("kuota habis", a.error)
        assertFalse(a.message().has("tool_calls"))
    }

    // ---- RetryPolicy ----
    @Test fun backoffGrowsAndHonorsRetryAfter() {
        assertEquals(1000L, RetryPolicy.backoffMs(0, null, 0.0))
        assertEquals(2000L, RetryPolicy.backoffMs(1, null, 0.0))
        assertEquals(4499L, RetryPolicy.backoffMs(2, null, 0.999))
        assertEquals(7000L, RetryPolicy.backoffMs(0, 7, 0.5))
        assertEquals(RetryPolicy.MAX_RETRY_AFTER_MS, RetryPolicy.backoffMs(0, 600, 0.5))
        assertEquals(RetryPolicy.MAX_RETRY_AFTER_MS, RetryPolicy.backoffMs(9, null, 0.0))
    }

    @Test fun classifiesCodes() {
        for (c in listOf(408, 429, 500, 503)) assertTrue("$c", RetryPolicy.isTransient(c))
        for (c in listOf(400, 401, 404, 422)) assertFalse("$c", RetryPolicy.isTransient(c))
        for (c in listOf(401, 402, 403, 429, 502)) assertTrue("$c", RetryPolicy.isFailover(c))
        for (c in listOf(400, 404, 422)) assertFalse("$c", RetryPolicy.isFailover(c))
    }
}
