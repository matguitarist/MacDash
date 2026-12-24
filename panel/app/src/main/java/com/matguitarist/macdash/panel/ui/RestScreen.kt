package com.matguitarist.macdash.panel.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.BiasAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.matguitarist.macdash.panel.R
import com.matguitarist.macdash.panel.data.MacAlert
import kotlinx.coroutines.delay
import java.text.DateFormat
import java.util.Date
import kotlin.random.Random

/** Dim gray: readable in a dark room, gentle on an OLED that's on all day. */
private val RestTextColor = Color(0xFF5A5A5A)

/**
 * Shown while nobody is at the Mac: a dim clock that moves to a new place every
 * minute, so no pixel stays lit in one spot. A tap anywhere wakes the panel.
 */
@Composable
fun RestScreen(waitingClaude: Int, waitingGemini: Int = 0, alert: MacAlert? = null, modifier: Modifier = Modifier) {
    var now by remember { mutableStateOf(Date()) }
    var bias by remember { mutableStateOf(0f to 0f) }
    LaunchedEffect(Unit) {
        var seconds = 0
        while (true) {
            now = Date()
            if (seconds % 60 == 0) bias = Random.nextFloat() * 1.6f - 0.8f to Random.nextFloat() * 1.6f - 0.8f
            seconds += 1
            delay(1_000)
        }
    }
    val x by animateFloatAsState(bias.first, tween(2_000), label = "restX")
    val y by animateFloatAsState(bias.second, tween(2_000), label = "restY")
    Box(modifier.fillMaxSize().background(Color.Black)) {
        Column(Modifier.align(BiasAlignment(x, y)), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(DateFormat.getTimeInstance(DateFormat.SHORT).format(now), fontSize = 88.sp,
                fontWeight = FontWeight.Light, color = RestTextColor)
            Text(DateFormat.getDateInstance(DateFormat.FULL).format(now), style = MaterialTheme.typography.titleMedium,
                color = RestTextColor)
            if (alert != null) {
                Spacer(Modifier.size(12.dp))
                Text(alertText(alert), style = MaterialTheme.typography.titleMedium, color = HotColor.copy(alpha = 0.55f))
            }
            if (waitingClaude > 0) {
                Spacer(Modifier.size(12.dp))
                Text(stringResource(R.string.rest_claude_waiting, waitingClaude),
                    style = MaterialTheme.typography.titleMedium, color = WaitingColor.copy(alpha = 0.55f))
            }
            if (waitingGemini > 0) {
                Spacer(Modifier.size(if (waitingClaude > 0) 4.dp else 12.dp))
                Text(stringResource(R.string.rest_gemini_waiting, waitingGemini),
                    style = MaterialTheme.typography.titleMedium, color = WaitingColor.copy(alpha = 0.55f))
            }
        }
    }
}

/**
 * "Your turn: <title>" across the top of every page when a session hands the turn
 * back. Tap it to bring the session forward on the Mac; × dismisses it.
 */
@Composable
fun ClaudeAlertBanner(
    title: String,
    project: String,
    others: Int,
    onOpen: () -> Unit,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Surface(
        shape = RoundedCornerShape(16.dp),
        color = Color(0xFF3A2A12),
        shadowElevation = 6.dp,
        modifier = modifier.widthIn(max = 560.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Row(
                Modifier.weight(1f, fill = false)
                    .clickable(onClickLabel = stringResource(R.string.claude_show_on_mac), onClick = onOpen)
                    .semantics(mergeDescendants = true) {}
                    .padding(start = 16.dp, top = 10.dp, bottom = 10.dp, end = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Surface(shape = CircleShape, color = WaitingColor, modifier = Modifier.size(10.dp)) {}
                Spacer(Modifier.width(12.dp))
                Column {
                    Text(stringResource(R.string.alert_your_turn, title), color = WaitingColor,
                        style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    val details = listOfNotNull(project,
                        if (others > 0) pluralStringResource(R.plurals.alert_others, others, others) else null,
                        stringResource(R.string.alert_tap_to_open)).joinToString(" · ")
                    Text(details, style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            IconButton(onClick = onDismiss) {
                Icon(Icons.Filled.Close, contentDescription = stringResource(R.string.alert_dismiss),
                    tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}
