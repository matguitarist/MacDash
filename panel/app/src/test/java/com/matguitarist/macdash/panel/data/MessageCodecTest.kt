package com.matguitarist.macdash.panel.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MessageCodecTest {
    private val base = """
        "type":"stats","timestamp":1,
        "cpu":{"total":12.4,"cores":[20.1,8.3]},
        "memory":{"usedBytes":9,"totalBytes":16,"compressedBytes":1,"swapUsedBytes":0},
        "network":{"receivedBytesPerSecond":125000,"sentBytesPerSecond":9000}
    """.trimIndent()

    private fun stats(extra: String = ""): StatsMessage {
        val message = MessageCodec.decode("{" + base + extra + "}")
        assertTrue("expected stats, got $message", message is AgentMessage.Stats)
        return (message as AgentMessage.Stats).value
    }

    @Test
    fun agentWithoutNewFieldsStillDecodes() {
        // An agent 0.1.0 sends no gpu, disks, thermal, power, nowPlaying or claude.
        val stats = stats()
        assertNull(stats.gpu)
        assertEquals(emptyList<DiskStats>(), stats.disks)
        assertNull(stats.thermal)
        assertNull(stats.power)
        assertNull(stats.nowPlaying)
        assertNull(stats.claude)
    }

    @Test
    fun newFieldsDecodeAndPartialOnesKeepDefaults() {
        val stats = stats(
            """,
            "thermal":{"socCelsius":54.9},
            "power":{"systemWatts":31.2},
            "nowPlaying":{"app":"Music","title":"Song","isPlaying":true},
            "claude":{"sessions":[{"id":"0804384b","title":"Continue project","project":"MacDash",
                "state":"waiting","lastActivity":1764640000000}],
                "today":[{"model":"claude-opus-5-5","outputTokens":667592}]}
            """
        )
        assertEquals(54.9, stats.thermal!!.socCelsius!!, 0.0)
        assertEquals("nominal", stats.thermal!!.state)
        assertNull(stats.power!!.gpuWatts)
        assertEquals("Song", stats.nowPlaying!!.title)
        assertNull(stats.nowPlaying!!.artist)
        assertEquals("waiting", stats.claude!!.sessions.single().state)
        assertEquals(0L, stats.claude!!.today.single().cacheReadTokens)
    }

    @Test
    fun unknownFieldsAndTypesAreIgnored() {
        assertTrue(MessageCodec.decode("{" + base + ""","futureThing":{"a":1}}""") is AgentMessage.Stats)
        assertNull(MessageCodec.decode("""{"type":"somethingNew"}"""))
        assertNull(MessageCodec.decode("not json"))
    }

    @Test
    fun helloActionsAndErrorsDecode() {
        val hello = MessageCodec.decode(
            """{"type":"hello","protocolVersion":1,"hostName":"Mac mini","agentVersion":"0.3.0",
               "actions":[{"id":"terminal","title":"Terminal","icon":"terminal"}]}"""
        ) as AgentMessage.Hello
        assertEquals("terminal", hello.value.actions.single().id)
        val error = MessageCodec.decode("""{"type":"error","message":"Wrong pairing token"}""") as AgentMessage.Error
        assertEquals("Wrong pairing token", error.value.message)
    }

    @Test
    fun outgoingMessagesMatchTheProtocol() {
        assertEquals("""{"type":"auth","token":"K7QX4M"}""", MessageCodec.auth("K7QX4M"))
        assertEquals("""{"type":"runAction","id":"play-pause"}""", MessageCodec.runAction("play-pause"))
    }
}
