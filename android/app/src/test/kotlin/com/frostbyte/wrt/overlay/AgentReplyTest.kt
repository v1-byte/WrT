package com.frostbyte.wrt.overlay

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Skema, ekstraksi, dan pengurai balasan model agen. Tidak butuh perangkat. */
class AgentReplyTest {
    private fun ok(raw: String): JSONObject {
        val p = AgentReply.parse(raw)
        assertNotNull("seharusnya valid: ${p.error}", p.action)
        return p.action!!
    }

    @Test fun plainJson() {
        val o = ok("""{"action":"tap","id":3,"reason":"buka"}""")
        assertEquals("tap", o.getString("action"))
        assertEquals(3, o.getInt("id"))
    }

    @Test fun thinkBlockFenceAndSurroundingText() {
        val o = ok("<think>{\"action\":\"back\"}</think>Tentu:\n```json\n{\"action\":\"scroll_down\"}\n```\nSelesai.")
        assertEquals("scroll_down", o.getString("action"))
    }

    @Test fun lastActionObjectWins() {
        val o = ok("""{"action":"tap","id":1} lalu {"action":"back"}""")
        assertEquals("back", o.getString("action"))
    }

    @Test fun aliasesAreNormalized() {
        assertEquals("tap", ok("""{"action":"Click","id":2}""").getString("action"))
        assertEquals("done", ok("""{"action":"finish","message":"ok"}""").getString("action"))
        assertEquals("look", ok("""{"action":"screenshot"}""").getString("action"))
        assertEquals("tap_xy", ok("""{"action":"tap_point","x":10,"y":20}""").getString("action"))
    }

    @Test fun numbersWrittenAsTextAreFixed() {
        val o = ok("""{"action":"tap","id":"[3]"}""")
        assertEquals(3, o.getInt("id"))
        val t = ok("""{"action":"type","id":"5","text":"halo","submit":"true"}""")
        assertEquals(5, t.getInt("id"))
        assertTrue(t.getBoolean("submit"))
        assertEquals(4, ok("""{"action":"tap","id":4.0}""").getInt("id"))
    }

    @Test fun missingRequiredFieldsAreRejectedWithReason() {
        assertNull(AgentReply.parse("""{"action":"tap"}""").action)
        assertTrue(AgentReply.parse("""{"action":"tap"}""").error!!.contains("id"))
        assertNull(AgentReply.parse("""{"action":"type","id":2}""").action)
        assertNull(AgentReply.parse("""{"action":"open_app"}""").action)
        assertNull(AgentReply.parse("""{"action":"open_url","url":" "}""").action)
        assertNull(AgentReply.parse("""{"action":"tap_xy","x":10}""").action)
        assertNull(AgentReply.parse("""{"action":"tap_xy","x":1200,"y":5}""").action)
        assertNull(AgentReply.parse("""{"action":"terbang"}""").action)
        assertNull(AgentReply.parse("bukan json sama sekali").action)
    }

    @Test fun actionsWithoutFieldsAreValid() {
        for (a in listOf("scroll_down", "back", "home", "device_status", "look", "wait", "ask", "done")) {
            ok("""{"action":"$a"}""")
        }
    }

    @Test fun invalidLaterObjectFallsBackToEarlierValidOne() {
        val o = ok("""{"action":"back"} {"action":"tap"}""")
        assertEquals("back", o.getString("action"))
    }

    @Test fun braceInsideStringDoesNotBreakExtraction() {
        val o = ok("""kata {"action":"type","id":1,"text":"a } b { c"}""")
        assertEquals("a } b { c", o.getString("text"))
    }

    @Test fun extractPrefersToolCallArguments() {
        val msg = JSONObject(
            """{"content":null,"tool_calls":[{"type":"function","function":{"name":"act","arguments":"{\"action\":\"tap\",\"id\":7}"}}]}"""
        )
        assertEquals(7, ok(AgentReply.extract(msg)).getInt("id"))
    }

    @Test fun extractHandlesActionNameAsFunctionName() {
        val msg = JSONObject(
            """{"tool_calls":[{"function":{"name":"tap","arguments":"{\"id\":9}"}}]}"""
        )
        val o = ok(AgentReply.extract(msg))
        assertEquals("tap", o.getString("action"))
        assertEquals(9, o.getInt("id"))
    }

    @Test fun extractFallsBackToContentWhenNoToolCall() {
        val msg = JSONObject("""{"content":"{\"action\":\"back\"}"}""")
        assertEquals("back", ok(AgentReply.extract(msg)).getString("action"))
    }

    @Test fun extractFallsBackToContentWhenToolArgumentsEmpty() {
        val msg = JSONObject(
            """{"content":"{\"action\":\"home\"}","tool_calls":[{"function":{"name":"act","arguments":""}}]}"""
        )
        assertEquals("home", ok(AgentReply.extract(msg)).getString("action"))
    }

    @Test fun toolSpecListsEveryActionAndHidesVisualOnesWithoutVision() {
        val withV = AgentReply.toolSpec(true).getJSONObject(0).getJSONObject("function")
        val enumV = withV.getJSONObject("parameters").getJSONObject("properties")
            .getJSONObject("action").getJSONArray("enum")
        val all = (0 until enumV.length()).map { enumV.getString(it) }
        assertEquals(AgentReply.ACTIONS, all)
        assertEquals("act", withV.getString("name"))

        val noV = AgentReply.toolSpec(false).getJSONObject(0).getJSONObject("function")
        val enumN = noV.getJSONObject("parameters").getJSONObject("properties")
            .getJSONObject("action").getJSONArray("enum")
        val none = (0 until enumN.length()).map { enumN.getString(it) }
        assertFalse("tap_xy" in none)
        assertFalse("look" in none)
        assertFalse(noV.getJSONObject("parameters").getJSONObject("properties").has("x"))
    }

    @Test fun everyAliasTargetsAKnownAction() {
        for ((k, v) in AgentReply.ALIASES) assertTrue("$k -> $v", v in AgentReply.ACTIONS)
    }
}
