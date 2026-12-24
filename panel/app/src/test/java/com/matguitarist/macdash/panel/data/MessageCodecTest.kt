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
        assertNull(stats.gemini)
    }

    @Test
    fun timeMachineDecodesAndIsNullFromOldAgents() {
        assertNull(stats().timeMachine)
        val tm = stats(
            ""","timeMachine":{"lastBackup":1764636400,"running":true,"progress":0.42,"failed":false,"destination":"Backup"}"""
        ).timeMachine!!
        assertEquals(1764636400.0, tm.lastBackup!!, 0.0)
        assertTrue(tm.running)
        assertEquals(0.42, tm.progress!!, 0.0)
        assertEquals("Backup", tm.destination)
        val bare = stats(""","timeMachine":{"failed":true}""").timeMachine!!
        assertTrue(bare.failed)
        assertNull(bare.lastBackup)
        assertNull(bare.progress)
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
                "today":[{"model":"claude-opus-5-5","outputTokens":667592}],
                "limits":{"fiveHour":{"usedPercent":6,"resetsAt":1764627600000},"readAt":1764619140000}},
            "gemini":{"sessions":[{"id":"f8599134","title":"Gemini page","project":"MacDash",
                "state":"working","lastActivity":1764640000000,"model":"gemini-4-neon-medium"}],
                "today":[{"model":"gemini-4-neon-medium","inputTokens":17461,"outputTokens":341,"cacheReadTokens":15255}],
                "limits":{"groups":[{"name":"Gemini Models","fiveHour":{"usedPercent":17,"resetsAt":1764627600000},
                "week":{"usedPercent":14,"resetsAt":1765000000000}}],"readAt":1764619140000}}
            """
        )
        assertEquals(54.9, stats.thermal!!.socCelsius!!, 0.0)
        assertEquals("nominal", stats.thermal!!.state)
        assertNull(stats.power!!.gpuWatts)
        assertEquals("Song", stats.nowPlaying!!.title)
        assertNull(stats.nowPlaying!!.artist)
        assertEquals("waiting", stats.claude!!.sessions.single().state)
        assertEquals(0L, stats.claude!!.today.single().cacheReadTokens)
        val limits = stats.claude!!.limits!!
        assertEquals(6.0, limits.fiveHour!!.usedPercent, 0.0)
        assertNull(limits.week)
        assertEquals("working", stats.gemini!!.sessions.single().state)
        assertEquals(15255L, stats.gemini!!.today.single().cacheReadTokens)
        assertEquals(17.0, stats.gemini!!.limits!!.groups.single().fiveHour!!.usedPercent, 0.0)
    }

    @Test
    fun reorderSendsEveryIdInTheNewOrder() {
        assertEquals("""{"type":"reorderActions","ids":["b","a"]}""", MessageCodec.reorderActions(listOf("b", "a")))
    }

    @Test
    fun paceFollowsTheClock() {
        val hour = 3_600_000L
        // 5-hour window resetting at 5 h: at 2 h, 40 % of it has gone by.
        val window = ClaudeLimitWindow(usedPercent = 30.0, resetsAt = 5 * hour)
        assertEquals(0.4, window.elapsedAt(2 * hour, ClaudeLimitWindow.FIVE_HOURS_MS), 1e-9)
        assertEquals(false, window.aheadOfPace(2 * hour, ClaudeLimitWindow.FIVE_HOURS_MS))
        assertEquals(true, window.copy(usedPercent = 50.0).aheadOfPace(2 * hour, ClaudeLimitWindow.FIVE_HOURS_MS))
        // Too early to judge: 20 minutes in.
        assertEquals(false, window.copy(usedPercent = 50.0).aheadOfPace(hour / 3, ClaudeLimitWindow.FIVE_HOURS_MS))
    }

    @Test
    fun aLimitPastItsResetIsEmpty() {
        val window = ClaudeLimitWindow(usedPercent = 42.0, resetsAt = 1_000)
        assertEquals(42.0, window.usedAt(999), 0.0)
        assertEquals(0.0, window.usedAt(1_000), 0.0)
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

    @Test
    fun agent050PagesDecode() {
        val stats = stats(
            """,
            "tasks":{"today":[{"id":"685ef831","title":"Pick a real name","project":"MacDash Roadmap","deadline":"2026-12-05"}],
                "inbox":[],"todayTotal":1,"inboxTotal":0},
            "presence":{"idleSeconds":402,"screenLocked":false,"displaysAsleep":true},
            "controls":{"outputs":[{"id":"BuiltInSpeakerDevice","name":"Mac mini Speakers"}],
                "output":"BuiltInSpeakerDevice","volume":0.5,"microphone":"Scarlett","microphoneMuted":true,"keepAwake":false}
            """
        )
        assertEquals("Pick a real name", stats.tasks!!.today.single().title)
        assertNull(stats.tasks!!.today.single().heading)
        assertNull(stats.tasks!!.problem)
        assertTrue(stats.presence!!.displaysAsleep)
        assertEquals(0.5, stats.controls!!.volume!!, 0.0)
        assertNull(stats.controls!!.muted)
        assertEquals(true, stats.controls!!.microphoneMuted)
    }

    @Test
    fun controlsSendOnlyTheirOwnField() {
        assertEquals("""{"type":"control","name":"volume","level":0.42}""", MessageCodec.control("volume", level = 0.42))
        assertEquals("""{"type":"control","name":"microphone","on":true}""", MessageCodec.control("microphone", on = true))
        assertEquals("""{"type":"control","name":"lockScreen"}""", MessageCodec.control("lockScreen"))
        assertEquals("""{"type":"completeTask","id":"685ef831"}""", MessageCodec.completeTask("685ef831"))
        assertEquals("""{"type":"focusSession","id":"0804384b"}""", MessageCodec.focusSession("0804384b"))
    }

    @Test
    fun pairingUriParsesPinnedTlsTarget() {
        val fp = "a".repeat(64)
        val target = PairingUri.parse("macdash://pair?host=192.168.1.42&port=8766&token=k7qx4m&fp=$fp")!!
        assertEquals("192.168.1.42", target.host)
        assertEquals(8766, target.port)
        assertEquals("K7QX4M", target.token)
        assertEquals(fp, target.certFingerprint)
        assertTrue(target.isTls)
        assertEquals("wss://192.168.1.42:8766", target.url)
        assertNull(PairingUri.parse("https://example.com"))
        assertNull(PairingUri.parse("macdash://pair?host=192.168.1.42&port=8766&token=K7QX4M&fp=short"))
    }

    @Test
    fun detailsDecodeWithAndWithoutProcesses() {
        val cpu = MessageCodec.decode(
            """{"type":"details","metric":"cpu","times":[1000,11000],"series":[[24.4,30]],
               "processes":[{"id":3180,"name":"java","value":83.9,"canQuit":true}]}""",
        ) as AgentMessage.Details
        assertEquals(listOf(1000L, 11000L), cpu.value.times)
        assertEquals(ProcessUsage(3180, "java", 83.9, true), cpu.value.processes?.single())
        val network = MessageCodec.decode(
            """{"type":"details","metric":"network","times":[1000],"series":[[1],[2]]}""",
        ) as AgentMessage.Details
        assertEquals(null, network.value.processes)
        assertEquals(2, network.value.series.size)
    }

    @Test
    fun newMessagesReadAsTheAgentExpects() {
        assertEquals("""{"type":"panel","name":"Pixel 7 Pro"}""", MessageCodec.panel("Pixel 7 Pro"))
        assertEquals("""{"type":"details","name":"gpu"}""", MessageCodec.details("gpu"))
        assertEquals("""{"type":"quitProcess","id":"42"}""", MessageCodec.quitProcess(42))
    }

    @Test
    fun agentVersionsCompareByNumber() {
        fun hello(version: String) = HelloMessage(protocolVersion = 1, agentVersion = version, hostName = "Mac", actions = emptyList())
        assertEquals(true, hello("0.8.0").isAtLeast(0, 8))
        assertEquals(true, hello("0.10.0").isAtLeast(0, 8))
        assertEquals(true, hello("1.0").isAtLeast(0, 8))
        assertEquals(false, hello("0.7.0").isAtLeast(0, 8))
    }
}
