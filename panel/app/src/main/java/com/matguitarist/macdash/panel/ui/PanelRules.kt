package com.matguitarist.macdash.panel.ui

import com.matguitarist.macdash.panel.data.ClaudeLimitWindow
import com.matguitarist.macdash.panel.data.ClaudeSession
import com.matguitarist.macdash.panel.data.PresenceStats
import com.matguitarist.macdash.panel.data.StatsMessage

/** Pages shown in the pager; unused tools are hidden automatically once stats arrive. */
enum class PanelPage { Dashboard, Claude, Gemini, Today, Controls }

/** Visual urgency for a page's status dot in the bottom strip. */
enum class PageDotStatus { None, Working, Attention, Critical }

/** When to chime, and when to rest the screen: plain functions, so tests can check them. */
object PanelRules {
    /** The Mac counts as away after this long without a key or mouse event. */
    const val IDLE_SECONDS = 5 * 60
    /** A touch keeps the panel awake this long. */
    const val TOUCH_GRACE_MS = 60_000L
    /** A lost connection rests the screen after this long. */
    const val OFFLINE_GRACE_MS = 60_000L

    /** Auto-hide Claude, Gemini, or Thimble when that tool isn't installed on the Mac. */
    fun visiblePages(stats: StatsMessage?): List<PanelPage> = buildList {
        add(PanelPage.Dashboard)
        if (stats == null || stats.claude != null) add(PanelPage.Claude)
        if (stats == null || stats.gemini != null) add(PanelPage.Gemini)
        if (stats == null || (stats.tasks != null && stats.tasks.problem != "Thimble isn't installed")) {
            add(PanelPage.Today)
        }
        add(PanelPage.Controls)
    }

    /** Status dot for Claude or Gemini: critical on >=90% quota, attention on waiting/pace/>=80%, green on working. */
    fun sessionPageStatus(
        states: List<String>,
        windows: List<Pair<ClaudeLimitWindow?, Long>>,
        now: Long,
    ): PageDotStatus {
        val criticalQuota = windows.any { (w, _) -> w != null && w.resetsAt > 0L && w.usedAt(now) >= 90.0 }
        if (criticalQuota) return PageDotStatus.Critical
        val waiting = states.any { it == "waiting" }
        val highOrAhead = windows.any { (w, len) ->
            w != null && w.resetsAt > 0L && (w.usedAt(now) >= 80.0 || w.aheadOfPace(now, len))
        }
        if (waiting || highOrAhead) return PageDotStatus.Attention
        if (states.any { it == "working" }) return PageDotStatus.Working
        return PageDotStatus.None
    }

    /**
     * Sessions that just handed the turn back: working in the last stats, waiting now.
     * With no previous stats (just connected) nothing is new, so a reconnect doesn't chime.
     */
    fun newlyWaiting(previous: Map<String, String>?, sessions: List<ClaudeSession>): List<ClaudeSession> {
        if (previous == null) return emptyList()
        return sessions.filter { it.state == "waiting" && previous[it.id] == "working" }
    }

    /** Same check for any session list given its id and state. */
    fun <T> newlyWaitingSessions(
        previous: Map<String, String>?,
        sessions: List<T>,
        idOf: (T) -> String,
        stateOf: (T) -> String,
    ): List<T> {
        if (previous == null) return emptyList()
        return sessions.filter { stateOf(it) == "waiting" && previous[idOf(it)] == "working" }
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
