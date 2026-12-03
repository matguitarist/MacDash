package com.matguitarist.macdash.panel.ui

import com.matguitarist.macdash.panel.data.ClaudeSession
import com.matguitarist.macdash.panel.data.PresenceStats

/** When to chime, and when to rest the screen: plain functions, so tests can check them. */
object PanelRules {
    /** The Mac counts as away after this long without a key or mouse event. */
    const val IDLE_SECONDS = 5 * 60
    /** A touch keeps the panel awake this long. */
    const val TOUCH_GRACE_MS = 60_000L
    /** A lost connection rests the screen after this long. */
    const val OFFLINE_GRACE_MS = 60_000L

    /**
     * Sessions that just handed the turn back: working in the last stats, waiting now.
     * With no previous stats (just connected) nothing is new, so a reconnect doesn't chime.
     */
    fun newlyWaiting(previous: Map<String, String>?, sessions: List<ClaudeSession>): List<ClaudeSession> {
        if (previous == null) return emptyList()
        return sessions.filter { it.state == "waiting" && previous[it.id] == "working" }
    }

    /**
     * Rest when nobody is at the Mac (locked, displays asleep, idle) or the Mac is
     * out of reach, unless someone touched the phone a moment ago.
     */
    fun shouldRest(
        presence: PresenceStats?,
        connected: Boolean,
        offlineSinceMs: Long?,
        lastTouchMs: Long,
        now: Long,
    ): Boolean {
        if (now - lastTouchMs < TOUCH_GRACE_MS) return false
        if (!connected) return offlineSinceMs != null && now - offlineSinceMs >= OFFLINE_GRACE_MS
        presence ?: return false
        return presence.screenLocked || presence.displaysAsleep || presence.idleSeconds >= IDLE_SECONDS
    }

    /** A small orbit, in dp, that moves still pixels a little every few minutes (OLED). */
    val shiftSteps: List<Pair<Int, Int>> = listOf(
        0 to 0, 2 to 0, 2 to 2, 0 to 2, -2 to 2, -2 to 0, -2 to -2, 0 to -2, 2 to -2,
    )
}
