package com.matguitarist.macdash.panel.ui

import android.content.res.Configuration
import android.text.format.DateUtils
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.NotificationsActive
import androidx.compose.material.icons.filled.NotificationsOff
import androidx.compose.material3.Icon
import androidx.compose.material3.IconToggleButton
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.matguitarist.macdash.panel.R
import com.matguitarist.macdash.panel.data.ClaudeLimitWindow
import com.matguitarist.macdash.panel.data.GeminiLimitGroup
import com.matguitarist.macdash.panel.data.GeminiLimits
import com.matguitarist.macdash.panel.data.GeminiSession
import com.matguitarist.macdash.panel.data.GeminiStats

private val GeminiTokenColor = Color(0xFF8AB4F8)
private val GeminiLimitHighColor = Color(0xFFEF5350)

/** Limits older than this say when Antigravity last reported them. */
private const val GEMINI_STALE_LIMITS_MS = 15 * DateUtils.MINUTE_IN_MILLIS

/** Third page: Gemini / Antigravity's plan limits, today's tokens and active sessions on the Mac. */
@Composable
fun GeminiScreen(
    gemini: GeminiStats?,
    now: Long,
    chimeOn: Boolean,
    onChime: (Boolean) -> Unit,
    onFocusSession: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    Column(modifier.fillMaxSize().padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PageTitle(stringResource(R.string.gemini_title)) {
            IconToggleButton(checked = chimeOn, onCheckedChange = onChime) {
                Icon(
                    if (chimeOn) Icons.Filled.NotificationsActive else Icons.Filled.NotificationsOff,
                    contentDescription = stringResource(if (chimeOn) R.string.gemini_chime_on else R.string.gemini_chime_off),
                    tint = if (chimeOn) WaitingColor else MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        if (gemini == null) {
            Placeholder(stringResource(R.string.gemini_needs_agent))
            return@Column
        }
        val limits = gemini.limits?.takeIf { it.groups.isNotEmpty() }
        if (LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE && limits != null) {
            Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                GeminiLimitsTile(limits, now, Modifier.weight(1.5f).fillMaxHeight())
                GeminiTodayRow(gemini, Modifier.weight(1f).fillMaxHeight())
            }
        } else {
            limits?.let { GeminiLimitsTile(it, now, Modifier.fillMaxWidth()) }
            GeminiTodayRow(gemini, Modifier.fillMaxWidth())
        }
        Tile(stringResource(R.string.claude_sessions), Modifier.fillMaxWidth().weight(1f)) {
            if (gemini.sessions.isEmpty()) {
                Placeholder(stringResource(R.string.gemini_no_sessions))
            } else {
                LazyColumn(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    items(gemini.sessions, key = { it.id }) { GeminiSessionRow(it, now, onFocusSession) }
                }
            }
        }
    }
}

@Composable
private fun GeminiLimitsTile(limits: GeminiLimits, now: Long, modifier: Modifier) {
    val title = stringResource(R.string.claude_limits) + if (now - limits.readAt > GEMINI_STALE_LIMITS_MS) {
        " · " + stringResource(
            R.string.claude_limit_updated,
            DateUtils.getRelativeTimeSpanString(limits.readAt, now, DateUtils.MINUTE_IN_MILLIS),
        )
    } else ""
    Tile(title, modifier) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            limits.groups.forEach { group ->
                GeminiLimitGroupRow(group, now)
            }
        }
    }
}

@Composable
private fun GeminiLimitGroupRow(group: GeminiLimitGroup, now: Long) {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(
            group.name,
            style = MaterialTheme.typography.labelMedium,
            fontWeight = FontWeight.Medium,
            color = MaterialTheme.colorScheme.onSurface,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
            GeminiLimitFigure(
                stringResource(R.string.claude_limit_five_hours),
                group.fiveHour,
                ClaudeLimitWindow.FIVE_HOURS_MS,
                now,
                Modifier.weight(1f),
            )
            GeminiLimitFigure(
                stringResource(R.string.claude_limit_week),
                group.week,
                ClaudeLimitWindow.WEEK_MS,
                now,
                Modifier.weight(1f),
            )
        }
    }
}

@Composable
private fun GeminiLimitFigure(
    label: String,
    window: ClaudeLimitWindow?,
    lengthMs: Long,
    now: Long,
    modifier: Modifier,
) {
    val unused = window != null && window.resetsAt <= 0L
    val used = if (unused) 0.0 else (window?.usedAt(now) ?: 0.0)
    val ahead = !unused && window?.aheadOfPace(now, lengthMs) == true
    val color = when {
        used >= 90 -> GeminiLimitHighColor
        used >= 75 || ahead -> WaitingColor
        else -> WorkingColor
    }
    Column(modifier.semantics(mergeDescendants = true) {}) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(label, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(
                if (window == null) "–" else Format.percent(used),
                fontSize = 18.sp,
                fontWeight = FontWeight.SemiBold,
                color = color,
                maxLines = 1,
            )
            if (ahead) {
                Text(
                    stringResource(R.string.claude_limit_ahead),
                    style = MaterialTheme.typography.labelSmall,
                    color = color,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        UsageBar(
            (used / 100).toFloat(),
            color,
            Modifier.fillMaxWidth().padding(vertical = 2.dp),
            marker = window?.takeIf { !unused && now < it.resetsAt }?.elapsedAt(now, lengthMs)?.toFloat(),
        )
        if (window != null) {
            Text(
                geminiResetText(window, now),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun geminiResetText(window: ClaudeLimitWindow, now: Long): String {
    if (window.resetsAt <= 0L) return stringResource(R.string.gemini_limit_unused)
    if (now >= window.resetsAt) return stringResource(R.string.claude_limit_started_over)
    val context = LocalContext.current
    return if (DateUtils.isToday(window.resetsAt)) {
        stringResource(
            R.string.claude_limit_resets_at,
            DateUtils.formatDateTime(context, window.resetsAt, DateUtils.FORMAT_SHOW_TIME),
        )
    } else {
        stringResource(
            R.string.claude_limit_resets_on,
            DateUtils.formatDateTime(
                context,
                window.resetsAt,
                DateUtils.FORMAT_SHOW_WEEKDAY or DateUtils.FORMAT_ABBREV_WEEKDAY or DateUtils.FORMAT_SHOW_TIME,
            ),
        )
    }
}

@Composable
private fun GeminiTodayRow(gemini: GeminiStats, modifier: Modifier) {
    var expanded by remember { mutableStateOf(false) }
    val output = gemini.today.sumOf { it.outputTokens }
    val input = gemini.today.sumOf { it.inputTokens }
    val cacheRead = gemini.today.sumOf { it.cacheReadTokens }
    val models = gemini.today.joinToString(" · ") { Format.modelName(it.model) }
    val tileModifier = if (gemini.today.isNotEmpty()) {
        modifier
            .clip(RoundedCornerShape(16.dp))
            .clickable(onClickLabel = stringResource(R.string.today_breakdown_toggle)) { expanded = !expanded }
    } else modifier
    Tile(stringResource(R.string.claude_today) + if (models.isEmpty()) "" else " · $models", tileModifier) {
        if (expanded && gemini.today.isNotEmpty()) {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                gemini.today.forEach { usage ->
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
                            "${Format.count(usage.outputTokens)} / ${Format.count(usage.inputTokens)} / ${Format.count(usage.cacheReadTokens)}",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                        )
                    }
                }
            }
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(28.dp)) {
                GeminiTokenFigure(stringResource(R.string.claude_output_tokens), output, GeminiTokenColor)
                GeminiTokenFigure(stringResource(R.string.claude_input_tokens), input, MaterialTheme.colorScheme.onSurface)
                GeminiTokenFigure(
                    stringResource(R.string.claude_cache_tokens),
                    cacheRead,
                    MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}

@Composable
private fun GeminiTokenFigure(label: String, value: Long, color: Color) {
    Column {
        Text(label, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(Format.count(value), fontSize = 26.sp, fontWeight = FontWeight.SemiBold, color = color, maxLines = 1)
    }
}

@Composable
private fun GeminiSessionRow(session: GeminiSession, now: Long, onFocus: (String) -> Unit) {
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
            Text(
                session.title,
                style = MaterialTheme.typography.bodyLarge,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                details,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Spacer(Modifier.width(12.dp))
        Box(Modifier.padding(start = 4.dp)) {
            Surface(shape = RoundedCornerShape(8.dp), color = stateColor.copy(alpha = 0.18f)) {
                Text(
                    stateText,
                    color = stateColor,
                    style = MaterialTheme.typography.labelMedium,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                )
            }
        }
    }
}
