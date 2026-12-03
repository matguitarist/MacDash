package com.matguitarist.macdash.panel.ui

import com.matguitarist.macdash.panel.data.ClaudeSession
import com.matguitarist.macdash.panel.data.PresenceStats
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
}
