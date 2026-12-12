package com.matguitarist.macdash.panel.ui

import com.matguitarist.macdash.panel.data.ClaudeLimitWindow
import com.matguitarist.macdash.panel.data.ClaudeSession
import com.matguitarist.macdash.panel.data.CpuStats
import com.matguitarist.macdash.panel.data.GeminiStats
import com.matguitarist.macdash.panel.data.MemoryStats
import com.matguitarist.macdash.panel.data.NetworkStats
import com.matguitarist.macdash.panel.data.PresenceStats
import com.matguitarist.macdash.panel.data.StatsMessage
import com.matguitarist.macdash.panel.data.TasksStats
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PanelRulesTest {
    private fun session(id: String, state: String) = ClaudeSession(id, "Title $id", "MacDash", state, 0)

    @Test
    fun chimesOnlyWhenWorkTurnsIntoYourTurn() {
        val previous = mapOf("a" to "working", "b" to "waiting", "c" to "working")
        val now = listOf(session("a", "waiting"), session("b", "waiting"), session("c", "working"), session("d", "waiting"))
        // b was already waiting, c still works, d is new: only a handed the turn back.
        assertEquals(listOf("a"), PanelRules.newlyWaiting(previous, now).map { it.id })
    }

    @Test
    fun noChimeRightAfterConnecting() {
        assertTrue(PanelRules.newlyWaiting(null, listOf(session("a", "waiting"))).isEmpty())
    }

    private val now = 10_000_000L
    private val longAgo = now - 10 * 60_000L

    @Test
    fun restsWhenNobodyIsAtTheMac() {
        val idle = PresenceStats(idleSeconds = PanelRules.IDLE_SECONDS)
        assertTrue(PanelRules.shouldRest(idle, connected = true, offlineSinceMs = null, lastTouchMs = longAgo, now = now))
        assertTrue(PanelRules.shouldRest(PresenceStats(screenLocked = true), true, null, longAgo, now))
        assertTrue(PanelRules.shouldRest(PresenceStats(displaysAsleep = true), true, null, longAgo, now))
        assertFalse(PanelRules.shouldRest(PresenceStats(idleSeconds = 30), true, null, longAgo, now))
    }

    @Test
    fun aTouchKeepsThePanelAwakeForAMinute() {
        val locked = PresenceStats(screenLocked = true)
        assertFalse(PanelRules.shouldRest(locked, true, null, lastTouchMs = now - 30_000L, now = now))
        assertTrue(PanelRules.shouldRest(locked, true, null, lastTouchMs = now - 61_000L, now = now))
    }

    @Test
    fun restsAMinuteAfterTheMacIsOutOfReach() {
        assertFalse(PanelRules.shouldRest(null, connected = false, offlineSinceMs = now - 30_000L, lastTouchMs = longAgo, now = now))
        assertTrue(PanelRules.shouldRest(null, connected = false, offlineSinceMs = now - 60_000L, lastTouchMs = longAgo, now = now))
    }

    @Test
    fun olderAgentsWithoutPresenceNeverRest() {
        assertFalse(PanelRules.shouldRest(null, connected = true, offlineSinceMs = null, lastTouchMs = longAgo, now = now))
    }

    @Test
    fun hidesPagesForMissingTools() {
        val base = StatsMessage(
            timestamp = now,
            cpu = CpuStats(1.0, listOf(1.0)),
            memory = MemoryStats(1, 2, 0, 0),
            network = NetworkStats(0, 0),
            claude = null,
            gemini = GeminiStats(),
            tasks = TasksStats(problem = "Thimble isn't installed"),
        )
        assertEquals(
            listOf(PanelPage.Dashboard, PanelPage.Gemini, PanelPage.Controls),
            PanelRules.visiblePages(base),
        )
    }

    @Test
    fun statusDotReflectsSessionsAndQuotaThresholds() {
        val future = now + 3_600_000L
        assertEquals(PageDotStatus.None, PanelRules.sessionPageStatus(emptyList(), emptyList(), now))
        assertEquals(PageDotStatus.Working, PanelRules.sessionPageStatus(listOf("working"), emptyList(), now))
        assertEquals(PageDotStatus.Attention, PanelRules.sessionPageStatus(listOf("working", "waiting"), emptyList(), now))
        assertEquals(
            PageDotStatus.Attention,
            PanelRules.sessionPageStatus(emptyList(), listOf(ClaudeLimitWindow(82.0, future) to ClaudeLimitWindow.FIVE_HOURS_MS), now),
        )
        assertEquals(
            PageDotStatus.Critical,
            PanelRules.sessionPageStatus(listOf("working"), listOf(ClaudeLimitWindow(92.0, future) to ClaudeLimitWindow.FIVE_HOURS_MS), now),
        )
    }
}
