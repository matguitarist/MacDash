package com.matguitarist.macdash.panel.ui

import android.text.format.DateUtils
import android.content.res.Configuration
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.height
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.clickable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.NotificationsActive
import androidx.compose.material.icons.filled.NotificationsOff
import androidx.compose.material3.Icon
import androidx.compose.material3.IconToggleButton
import androidx.compose.ui.draw.clip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.matguitarist.macdash.panel.R
import com.matguitarist.macdash.panel.data.ClaudeLimitWindow
import com.matguitarist.macdash.panel.data.ClaudeLimits
import com.matguitarist.macdash.panel.data.ClaudeSession
import com.matguitarist.macdash.panel.data.ClaudeStats

internal val WaitingColor = Color(0xFFFFB74D)
internal val WorkingColor = Color(0xFF66BB6A)
private val TokenColor = Color(0xFFD97757)
internal val LimitHighColor = Color(0xFFEF5350)

/** Limits older than this say when Claude Code last reported them. */
private const val STALE_LIMITS_MS = 15 * DateUtils.MINUTE_IN_MILLIS

/** Second page: Claude Code's plan limits, today's tokens and sessions on the Mac. */
@Composable
fun ClaudeScreen(
    claude: ClaudeStats?,
    now: Long,
    chimeOn: Boolean,
    onChime: (Boolean) -> Unit,
    onFocusSession: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    Column(modifier.fillMaxSize().padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PageTitle(stringResource(R.string.claude_title)) {
            // The chime when a session hands the turn back; its state in the icon and in words for TalkBack.
            IconToggleButton(checked = chimeOn, onCheckedChange = onChime) {
                Icon(
                    if (chimeOn) Icons.Filled.NotificationsActive else Icons.Filled.NotificationsOff,
                    contentDescription = stringResource(if (chimeOn) R.string.claude_chime_on else R.string.claude_chime_off),
                    tint = if (chimeOn) WaitingColor else MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        if (claude == null) {
            Placeholder(stringResource(R.string.claude_needs_agent))
            return@Column
        }
        // Side by side in landscape, to leave the sessions more room; stacked in portrait, where they wouldn't fit.
        val limits = claude.limits
        if (LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE && limits != null) {
            Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                // Limits get the wider share: "Ahead of pace · Resets Mon 7:00 a.m." needs it, the three token counts don't.
                LimitsRow(limits, now, Modifier.weight(1.4f).fillMaxHeight())
                TodayRow(claude, Modifier.weight(1f).fillMaxHeight())
            }
        } else {
            limits?.let { LimitsRow(it, now, Modifier.fillMaxWidth()) }
            TodayRow(claude, Modifier.fillMaxWidth())
        }
        Tile(stringResource(R.string.claude_sessions), Modifier.fillMaxWidth().weight(1f)) {
            if (claude.sessions.isEmpty()) {
                Placeholder(stringResource(R.string.claude_no_sessions))
            } else {
                LazyColumn(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    items(claude.sessions, key = { it.id }) { SessionRow(it, now, onFocusSession) }
                }
            }
        }
    }
}

@Composable
private fun LimitsRow(limits: ClaudeLimits, now: Long, modifier: Modifier) {
    val title = stringResource(R.string.claude_limits) + if (now - limits.readAt > STALE_LIMITS_MS) {
        " · " + stringResource(R.string.claude_limit_updated,
            DateUtils.getRelativeTimeSpanString(limits.readAt, now, DateUtils.MINUTE_IN_MILLIS))
    } else ""
    Tile(title, modifier) {
        Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) {
            LimitFigure(stringResource(R.string.claude_limit_five_hours), limits.fiveHour,
                ClaudeLimitWindow.FIVE_HOURS_MS, now, Modifier.weight(1f))
            LimitFigure(stringResource(R.string.claude_limit_week), limits.week,
                ClaudeLimitWindow.WEEK_MS, now, Modifier.weight(1f))
        }
    }
}

@Composable
private fun LimitFigure(label: String, window: ClaudeLimitWindow?, lengthMs: Long, now: Long, modifier: Modifier) {
    val used = window?.usedAt(now) ?: 0.0
    val ahead = window?.aheadOfPace(now, lengthMs) == true
    // Green while the bar stays behind the tick (time gone by); amber ahead of it or from 75 %.
    val color = when {
        used >= 90 -> LimitHighColor
        used >= 75 || ahead -> WaitingColor
        else -> WorkingColor
    }
    // One figure reads as one item to TalkBack: "5 hours, 42%, Resets at 5:20 PM".
    Column(modifier.semantics(mergeDescendants = true) {}) {
        Text(label, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(if (window == null) "–" else Format.percent(used), fontSize = 26.sp, fontWeight = FontWeight.SemiBold,
                color = color, maxLines = 1)
            // Ahead of pace in words as well as color, beside the number where there's room for it.
            if (ahead) {
                Spacer(Modifier.width(12.dp))
                Text(stringResource(R.string.claude_limit_ahead), style = MaterialTheme.typography.labelMedium,
                    color = color, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        UsageBar((used / 100).toFloat(), color, Modifier.fillMaxWidth().padding(vertical = 2.dp),
            marker = window?.takeIf { now < it.resetsAt }?.elapsedAt(now, lengthMs)?.toFloat())
        if (window != null) {
            Text(resetText(window, now), style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

/** "Resets at 5:20 PM" today, "Resets Mon 7:00 AM" later, in the phone's language and clock. */
@Composable
private fun resetText(window: ClaudeLimitWindow, now: Long): String {
    if (now >= window.resetsAt) return stringResource(R.string.claude_limit_started_over)
    val context = LocalContext.current
    return if (DateUtils.isToday(window.resetsAt)) {
        stringResource(R.string.claude_limit_resets_at,
            DateUtils.formatDateTime(context, window.resetsAt, DateUtils.FORMAT_SHOW_TIME))
    } else {
        stringResource(R.string.claude_limit_resets_on,
            DateUtils.formatDateTime(context, window.resetsAt,
                DateUtils.FORMAT_SHOW_WEEKDAY or DateUtils.FORMAT_ABBREV_WEEKDAY or DateUtils.FORMAT_SHOW_TIME))
    }
}

@Composable
private fun TodayRow(claude: ClaudeStats, modifier: Modifier) {
    var expanded by remember { mutableStateOf(false) }
    val output = claude.today.sumOf { it.outputTokens }
    // Fresh input includes what was written to the cache; reads are counted apart.
    val input = claude.today.sumOf { it.inputTokens + it.cacheWriteTokens }
    val cacheRead = claude.today.sumOf { it.cacheReadTokens }
    val models = claude.today.joinToString(" · ") { Format.modelName(it.model) }
    val tileModifier = if (claude.today.isNotEmpty()) {
        modifier
            .clip(RoundedCornerShape(16.dp))
            .clickable(onClickLabel = stringResource(R.string.today_breakdown_toggle)) { expanded = !expanded }
    } else modifier
    Tile(stringResource(R.string.claude_today) + if (models.isEmpty()) "" else " · $models", tileModifier) {
        if (expanded && claude.today.isNotEmpty()) {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                claude.today.forEach { usage ->
                    val freshIn = usage.inputTokens + usage.cacheWriteTokens
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            Format.modelName(usage.model),
                            style = MaterialTheme.typography.bodySmall,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier.weight(1f),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            "${Format.count(usage.outputTokens)} / ${Format.count(freshIn)} / ${Format.count(usage.cacheReadTokens)}",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                        )
                    }
                }
            }
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(28.dp)) {
                TokenFigure(stringResource(R.string.claude_output_tokens), output, TokenColor)
                TokenFigure(stringResource(R.string.claude_input_tokens), input, MaterialTheme.colorScheme.onSurface)
                TokenFigure(stringResource(R.string.claude_cache_tokens), cacheRead,
                    MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
private fun TokenFigure(label: String, value: Long, color: Color) {
    Column {
        Text(label, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(Format.count(value), fontSize = 26.sp, fontWeight = FontWeight.SemiBold, color = color, maxLines = 1)
    }
}

@Composable
private fun SessionRow(session: ClaudeSession, now: Long, onFocus: (String) -> Unit) {
    val waiting = session.state == "waiting"
    val stateText = stringResource(if (waiting) R.string.claude_state_waiting else R.string.claude_state_working)
    val stateColor = if (waiting) WaitingColor else WorkingColor
    val ago = if (now - session.lastActivity < DateUtils.MINUTE_IN_MILLIS) {
        stringResource(R.string.claude_just_now)
    } else {
        DateUtils.getRelativeTimeSpanString(session.lastActivity, now, DateUtils.MINUTE_IN_MILLIS).toString()
    }
    val details = listOfNotNull(session.project, session.model?.let(Format::modelName), ago).joinToString(" · ")

    Row(
        // One row reads as one item to TalkBack: "title, Your turn, project · model · 2 min ago".
        // A tap brings the session's terminal tab forward on the Mac.
        Modifier.fillMaxWidth()
            .clip(RoundedCornerShape(8.dp))
            .clickable(onClickLabel = stringResource(R.string.claude_show_on_mac)) { onFocus(session.id) }
            .semantics(mergeDescendants = true) {}
            .padding(vertical = 6.dp, horizontal = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Surface(shape = CircleShape, color = stateColor, modifier = Modifier.size(10.dp)) {}
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(session.title, style = MaterialTheme.typography.bodyLarge, maxLines = 1,
                overflow = TextOverflow.Ellipsis)
            Text(details, style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Spacer(Modifier.width(12.dp))
        // The state in words as well as color.
        Box(
            Modifier
                .padding(start = 4.dp)
                .then(Modifier),
        ) {
            Surface(shape = RoundedCornerShape(8.dp), color = stateColor.copy(alpha = 0.18f)) {
                Text(stateText, color = stateColor, style = MaterialTheme.typography.labelMedium,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp))
            }
        }
    }
}
