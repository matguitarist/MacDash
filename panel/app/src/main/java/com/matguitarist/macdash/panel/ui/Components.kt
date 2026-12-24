package com.matguitarist.macdash.panel.ui

import com.matguitarist.macdash.panel.LocalPanelBackdrop
import com.matguitarist.macdash.panel.R
import io.github.matguitarist.androidlib.glass.ContinuousCornerShape
import io.github.matguitarist.androidlib.glass.GlassPlatter
import io.github.matguitarist.androidlib.glass.maskClip
import androidx.compose.ui.res.stringResource
import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.VolumeDown
import androidx.compose.material.icons.automirrored.filled.VolumeOff
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material.icons.filled.Apps
import androidx.compose.material.icons.filled.Dashboard
import androidx.compose.material.icons.filled.Language
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Monitor
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Screenshot
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material.icons.filled.SkipPrevious
import androidx.compose.material.icons.filled.Terminal
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitLongPressOrCancellation
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.material3.ripple
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.changedToUp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.Alignment
import androidx.compose.foundation.layout.heightIn
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.matguitarist.macdash.panel.data.ActionInfo

/** Liquid Glass card with continuous corners and a small title, used by every stat tile. */
@Composable
fun Tile(
    title: String,
    modifier: Modifier = Modifier,
    /** Optional one-line status at the right end of the title row; must not add height. */
    trailing: (@Composable () -> Unit)? = null,
    /** Opens the tile's details; null when it has none. */
    onClick: (() -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val backdrop = LocalPanelBackdrop.current
    val shape = remember { ContinuousCornerShape(18.dp) }
    val tap = if (onClick == null) Modifier
        else Modifier.clickable(onClickLabel = stringResource(R.string.detail_open), onClick = onClick)
    Box(modifier = modifier.maskClip(shape).then(tap)) {
        GlassPlatter(
            wallpaper = backdrop.image,
            wallpaperX = backdrop.pan,
            frosted = true,
            dark = true,
            shape = shape,
            blur = 18.dp,
            modifier = Modifier.matchParentSize(),
            clip = false,
        )
        CompositionLocalProvider(LocalContentColor provides MaterialTheme.colorScheme.onSurface) {
            Column(modifier = Modifier.padding(14.dp)) {
                val titleText: @Composable () -> Unit = {
                    Text(
                        text = title.uppercase(),
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                if (trailing == null) {
                    titleText()
                } else {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        titleText()
                        Spacer(Modifier.weight(1f))
                        trailing()
                    }
                }
                Spacer(Modifier.height(4.dp))
                content()
            }
        }
    }
}

/**
 * Line chart of recent values with a soft gradient fill.
 * [maxValue] fixes the top of the scale (100 for percentages); null = auto-scale.
 */
@Composable
fun Sparkline(
    values: List<Float>,
    color: Color,
    modifier: Modifier = Modifier,
    maxValue: Float? = 100f,
) {
    Canvas(modifier = modifier) {
        if (values.size < 2) return@Canvas
        val top = (maxValue ?: values.max()).coerceAtLeast(1f)
        // Always span the full history width so the line scrolls in from the right.
        val stepX = size.width / (StatsHistory.MAX_POINTS - 1)
        val startX = size.width - stepX * (values.size - 1)

        fun pointAt(index: Int) = Offset(
            x = startX + index * stepX,
            y = size.height - (values[index].coerceIn(0f, top) / top) * size.height,
        )

        val line = Path().apply {
            moveTo(pointAt(0).x, pointAt(0).y)
            for (index in 1 until values.size) lineTo(pointAt(index).x, pointAt(index).y)
        }
        val fill = Path().apply {
            addPath(line)
            lineTo(pointAt(values.lastIndex).x, size.height)
            lineTo(startX, size.height)
            close()
        }

        drawPath(fill, Brush.verticalGradient(listOf(color.copy(alpha = 0.35f), Color.Transparent)))
        drawPath(line, color, style = Stroke(width = 2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
    }
}

/** Thin horizontal bar, 0–1 fill, with an optional tick at [marker] (0–1) standing above and below it. */
@Composable
fun UsageBar(fraction: Float, color: Color, modifier: Modifier = Modifier, marker: Float? = null) {
    if (marker == null) {
        BarTrack(fraction, color, modifier)
        return
    }
    Box(modifier.height(14.dp), contentAlignment = Alignment.CenterStart) {
        BarTrack(fraction, color, Modifier.fillMaxWidth())
        Box(Modifier.fillMaxWidth(marker.coerceIn(0f, 1f)).fillMaxHeight()) {
            Box(
                Modifier
                    .align(Alignment.CenterEnd)
                    .width(2.dp)
                    .fillMaxHeight()
                    .clip(RoundedCornerShape(1.dp))
                    .background(MaterialTheme.colorScheme.onSurface),
            )
        }
    }
}

@Composable
private fun BarTrack(fraction: Float, color: Color, modifier: Modifier) {
    Box(
        modifier = modifier
            .height(6.dp)
            .clip(RoundedCornerShape(3.dp))
            .background(MaterialTheme.colorScheme.surfaceVariant),
    ) {
        Box(
            Modifier
                .fillMaxHeight()
                .fillMaxWidth(fraction.coerceIn(0f, 1f))
                .background(color),
        )
    }
}

/** One vertical bar per CPU core. */
@Composable
fun CoreBars(cores: List<Double>, color: Color, modifier: Modifier = Modifier) {
    Row(modifier = modifier, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        cores.forEach { usage ->
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .clip(RoundedCornerShape(2.dp))
                    .background(MaterialTheme.colorScheme.surfaceVariant),
                contentAlignment = Alignment.BottomCenter,
            ) {
                Box(
                    Modifier
                        .fillMaxWidth()
                        .fillMaxHeight((usage / 100).toFloat().coerceIn(0f, 1f))
                        .background(color),
                )
            }
        }
    }
}

/**
 * Touch button for a Mac action. Flashes green/red when the agent answers.
 * A tap runs it. A hold doesn't: the grid around it takes the hold to move the
 * button ([lifted] while it does).
 */
@Composable
fun ActionButton(
    action: ActionInfo,
    feedback: Boolean?,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    lifted: Boolean = false,
) {
    val interactions = remember { MutableInteractionSource() }
    val tap by rememberUpdatedState(onClick)
    val scale by animateFloatAsState(if (lifted) 1.08f else 1f, label = "lift")
    val tintOverlay by animateColorAsState(
        targetValue = when (feedback) {
            true -> Color(0x8824B85A)
            false -> Color(0x88E53935)
            null -> if (lifted) Color.White.copy(alpha = 0.14f) else Color.Transparent
        },
        label = "actionFeedback",
    )
    val backdrop = LocalPanelBackdrop.current
    val shape = remember { ContinuousCornerShape(16.dp) }
    Box(
        modifier = modifier
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
                shadowElevation = if (lifted) 12.dp.toPx() else 0f
                this.shape = shape
            }
            .maskClip(shape)
            .indication(interactions, ripple())
            .semantics { role = Role.Button; onClick { tap(); true } }
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown()
                    val press = PressInteraction.Press(down.position)
                    interactions.tryEmit(press)
                    val held = awaitLongPressOrCancellation(down.id)
                    if (held == null) {
                        // Lifted before the hold: a tap, unless a scroll or swipe took the touch.
                        val up = currentEvent.changes.firstOrNull { it.id == down.id }
                        val tapped = up != null && up.changedToUp() && !up.isConsumed
                        interactions.tryEmit(if (tapped) PressInteraction.Release(press) else PressInteraction.Cancel(press))
                        if (tapped) {
                            up!!.consume()
                            tap()
                        }
                        return@awaitEachGesture
                    }
                    // Held: not a tap. The grid's own gesture moves the button.
                    interactions.tryEmit(PressInteraction.Cancel(press))
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        GlassPlatter(
            wallpaper = backdrop.image,
            wallpaperX = backdrop.pan,
            frosted = true,
            dark = true,
            shape = shape,
            blur = 14.dp,
            modifier = Modifier.matchParentSize(),
            clip = false,
        )
        if (tintOverlay != Color.Transparent) {
            Box(Modifier.matchParentSize().background(tintOverlay))
        }
        CompositionLocalProvider(LocalContentColor provides MaterialTheme.colorScheme.onSurface) {
            Column(
                modifier = Modifier.fillMaxSize().padding(8.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                Icon(
                    imageVector = iconFor(action.icon),
                    contentDescription = null,
                    modifier = Modifier.size(28.dp),
                    tint = MaterialTheme.colorScheme.primary,
                )
                Spacer(Modifier.height(4.dp))
                Text(
                    text = actionTitle(action.title),
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

/** Maps the agent's icon hints (see PROTOCOL.md) to Material icons. */
fun iconFor(name: String): ImageVector = when (name) {
    "play" -> Icons.Filled.PlayArrow
    "next" -> Icons.Filled.SkipNext
    "previous" -> Icons.Filled.SkipPrevious
    "volumeUp" -> Icons.AutoMirrored.Filled.VolumeUp
    "volumeDown" -> Icons.AutoMirrored.Filled.VolumeDown
    "mute" -> Icons.AutoMirrored.Filled.VolumeOff
    "terminal" -> Icons.Filled.Terminal
    "monitor" -> Icons.Filled.Monitor
    "screenshot" -> Icons.Filled.Screenshot
    "windows" -> Icons.Filled.Dashboard
    "lock" -> Icons.Filled.Lock
    "web" -> Icons.Filled.Language
    "app" -> Icons.Filled.Apps
    else -> Icons.Filled.TouchApp
}

/**
 * A page's title, the same height on every page (room for one 48 dp button at
 * the end), so swiping doesn't make the title jump.
 */
@Composable
fun PageTitle(text: String, trailing: @Composable () -> Unit = {}) {
    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(text, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold,
            modifier = Modifier.weight(1f))
        trailing()
    }
}

/** Small filler used when a tile has no data yet. */
@Composable
fun Placeholder(text: String, modifier: Modifier = Modifier) {
    Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Text(text, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** The agent's default buttons read in the phone's language; titles the owner wrote stay as written. */
@Composable
fun actionTitle(title: String): String = when (title) {
    "Play/Pause" -> stringResource(R.string.action_play_pause)
    "Previous" -> stringResource(R.string.action_previous)
    "Next" -> stringResource(R.string.action_next)
    "Mute" -> stringResource(R.string.action_mute)
    "Activity" -> stringResource(R.string.action_activity)
    "Screenshot" -> stringResource(R.string.action_screenshot)
    "Lock" -> stringResource(R.string.action_lock)
    else -> title
}
