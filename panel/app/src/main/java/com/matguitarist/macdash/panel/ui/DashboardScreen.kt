package com.matguitarist.macdash.panel.ui

import android.content.res.Configuration
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.zIndex
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cable
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.LinkOff
import androidx.compose.material.icons.filled.MusicNote
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material.icons.filled.SkipPrevious
import androidx.compose.foundation.layout.widthIn
import androidx.compose.ui.text.style.TextOverflow
import com.matguitarist.macdash.panel.data.NowPlayingStats
import androidx.compose.material.icons.filled.Wifi
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import com.matguitarist.macdash.panel.R
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.matguitarist.macdash.panel.data.ActionInfo
import com.matguitarist.macdash.panel.data.ConnectionStatus
import com.matguitarist.macdash.panel.data.HelloMessage
import com.matguitarist.macdash.panel.data.StatsMessage
import com.matguitarist.macdash.panel.data.TimeMachineStats
import kotlinx.coroutines.delay
import java.text.DateFormat
import java.util.Date

internal val CpuColor = Color(0xFF4FC3F7)
internal val GpuColor = Color(0xFFBA68C8)
internal val MemoryColor = Color(0xFF81C784)
internal val DownloadColor = Color(0xFF4DB6AC)
internal val UploadColor = Color(0xFFFFB74D)
private val DiskColor = Color(0xFF90A4AE)
internal val PowerColor = Color(0xFFFFD54F)
private val WarmColor = Color(0xFFFFB74D)
internal val HotColor = Color(0xFFE57373)

/**
 * True in portrait: tiles are narrow (about 120 dp in a row of three on a
 * Pixel 7 Pro) but tall, so a tile's details go under its big number. In
 * landscape they're wide and short, so details sit beside it.
 */
private val LocalStackDetails = compositionLocalOf { false }

@Composable
fun DashboardScreen(
    hello: HelloMessage,
    status: ConnectionStatus,
    stats: StatsMessage?,
    history: StatsHistory,
    actionFeedback: Map<String, Boolean>,
    onRunAction: (String) -> Unit,
    onMoveActions: (List<String>) -> Unit,
    onMediaPlayPause: () -> Unit,
    onMediaPrevious: () -> Unit,
    onMediaNext: () -> Unit,
    onDisconnect: () -> Unit,
    /** Null with agents before 0.8.0, which have no details to give. */
    onOpenDetails: ((DetailMetric) -> Unit)?,
) {
    val isLandscape = LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE

    CompositionLocalProvider(LocalStackDetails provides !isLandscape) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Header(hello, status, stats, onMediaPlayPause, onMediaPrevious, onMediaNext, onDisconnect)

        if (isLandscape) {
            Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                StatsGrid(stats, history, onOpenDetails, Modifier.weight(2f))
                ActionsGrid(hello.actions, actionFeedback, onRunAction, onMoveActions, columns = 3, modifier = Modifier.weight(1f))
            }
        } else {
            // Buttons take just their rows; the tiles get the rest, so their details aren't cut off.
            val rows = (hello.actions.size + 3) / 4
            val buttonHeight = 64.dp
            StatsGrid(stats, history, onOpenDetails, Modifier.weight(1f))
            ActionsGrid(hello.actions, actionFeedback, onRunAction, onMoveActions, columns = 4,
                modifier = Modifier.height(buttonHeight * rows + 8.dp * (rows - 1).coerceAtLeast(0)))
        }
    }
    }
}

@Composable
private fun Header(
    hello: HelloMessage,
    status: ConnectionStatus,
    stats: StatsMessage?,
    onMediaPlayPause: () -> Unit,
    onMediaPrevious: () -> Unit,
    onMediaNext: () -> Unit,
    onDisconnect: () -> Unit,
) {
    // Clock refreshes every second; the panel often sits on a desk as a clock too.
    var now by remember { mutableStateOf(Date()) }
    LaunchedEffect(Unit) {
        while (true) {
            now = Date()
            delay(1_000)
        }
    }

    // Landscape: one line, the name with its address beside it, so the tiles and the
    // last row of buttons fit. Portrait is narrow: the address goes under the name.
    val stacked = LocalStackDetails.current
    Row(if (stacked) Modifier else Modifier.height(36.dp), verticalAlignment = Alignment.CenterVertically) {
        val (statusColor, statusIcon) = when (status) {
            is ConnectionStatus.Connected ->
                Color(0xFF66BB6A) to if (status.target.isUsb) Icons.Filled.Cable else Icons.Filled.Wifi
            else -> Color(0xFFFFA726) to Icons.Filled.LinkOff
        }
        Surface(shape = CircleShape, color = statusColor, modifier = Modifier.size(10.dp)) {}
        Spacer(Modifier.width(8.dp))
        val nameAndAddress: @Composable (Modifier) -> Unit = { nameModifier ->
            Text(hello.hostName, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold,
                maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = nameModifier)
            if (!stacked) Spacer(Modifier.width(10.dp))
            val subtitle = when (status) {
                is ConnectionStatus.Connected -> stats?.network?.localAddress ?: stringResource(R.string.header_connected)
                is ConnectionStatus.Retrying -> stringResource(R.string.header_retrying, status.inSeconds,
                    status.reason.ifBlank { stringResource(R.string.connection_closed) })
                is ConnectionStatus.Connecting -> stringResource(R.string.header_reconnecting)
                ConnectionStatus.Idle -> stringResource(R.string.header_disconnected)
            }
            Text(subtitle, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = if (stacked) Modifier else Modifier.padding(bottom = 1.dp))
        }
        if (stacked) {
            Column(Modifier.weight(1f)) { nameAndAddress(Modifier) }
        } else {
            Row(Modifier.weight(1f), verticalAlignment = Alignment.Bottom) { nameAndAddress(Modifier.weight(1f, fill = false)) }
        }
        stats?.nowPlaying?.let {
            NowPlayingLine(
                nowPlaying = it,
                onPlayPause = onMediaPlayPause,
                onPrevious = onMediaPrevious,
                onNext = onMediaNext,
                modifier = Modifier.widthIn(max = 420.dp).padding(horizontal = 8.dp),
            )
        }
        Icon(statusIcon, contentDescription = null, tint = statusColor, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(12.dp))
        Text(
            DateFormat.getTimeInstance(DateFormat.SHORT).format(now),
            fontSize = 18.sp,
            fontWeight = FontWeight.Light,
        )
        IconButton(onClick = onDisconnect, modifier = Modifier.size(40.dp)) {
            Icon(Icons.Filled.LinkOff, contentDescription = stringResource(R.string.disconnect),
                tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

/** "♪ Title — Artist" with a thin progress bar and inline media controls, in the header. */
@Composable
private fun NowPlayingLine(
    nowPlaying: NowPlayingStats,
    onPlayPause: () -> Unit,
    onPrevious: () -> Unit,
    onNext: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f, fill = false)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    if (nowPlaying.isPlaying) Icons.Filled.MusicNote else Icons.Filled.Pause,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.size(16.dp),
                )
                Spacer(Modifier.width(6.dp))
                Text(
                    listOfNotNull(nowPlaying.title, nowPlaying.artist).joinToString(" — "),
                    style = MaterialTheme.typography.bodyMedium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            val duration = nowPlaying.durationSeconds
            val position = nowPlaying.positionSeconds
            if (duration != null && position != null && duration > 0) {
                Spacer(Modifier.height(4.dp))
                UsageBar((position / duration).toFloat(), MaterialTheme.colorScheme.primary, Modifier.fillMaxWidth())
            } else if (!nowPlaying.isPlaying) {
                Text(
                    stringResource(R.string.now_playing_paused),
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        Spacer(Modifier.width(4.dp))
        IconButton(onClick = onPrevious, modifier = Modifier.size(32.dp)) {
            Icon(
                Icons.Filled.SkipPrevious,
                contentDescription = stringResource(R.string.action_previous),
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.size(18.dp),
            )
        }
        IconButton(onClick = onPlayPause, modifier = Modifier.size(32.dp)) {
            Icon(
                if (nowPlaying.isPlaying) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                contentDescription = stringResource(R.string.action_play_pause),
                tint = MaterialTheme.colorScheme.primary,
                modifier = Modifier.size(20.dp),
            )
        }
        IconButton(onClick = onNext, modifier = Modifier.size(32.dp)) {
            Icon(
                Icons.Filled.SkipNext,
                contentDescription = stringResource(R.string.action_next),
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.size(18.dp),
            )
        }
    }
}

@Composable
private fun StatsGrid(
    stats: StatsMessage?,
    history: StatsHistory,
    onOpenDetails: ((DetailMetric) -> Unit)?,
    modifier: Modifier = Modifier,
) {
    fun open(metric: DetailMetric): (() -> Unit)? = onOpenDetails?.let { { it(metric) } }
    if (stats == null) {
        Placeholder(stringResource(R.string.waiting_stats), modifier)
        return
    }
    Column(modifier, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            CpuTile(stats, history, open(DetailMetric.Cpu), Modifier.weight(1f).fillMaxHeight())
            GpuTile(stats, history, open(DetailMetric.Gpu), Modifier.weight(1f).fillMaxHeight())
            // Agents before 0.2.0, and Macs without sensors, send neither field.
            if (stats.power != null || stats.thermal != null) {
                PowerTile(stats, history, open(DetailMetric.Power), Modifier.weight(1f).fillMaxHeight())
            }
        }
        Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            MemoryTile(stats, history, open(DetailMetric.Memory), Modifier.weight(1f).fillMaxHeight())
            NetworkTile(stats, history, open(DetailMetric.Network), Modifier.weight(1f).fillMaxHeight())
        }
        // Side by side in landscape: one disk per line left the rows above too short.
        if (stats.disks.isNotEmpty()) {
            DisksTile(stats, columns = if (LocalStackDetails.current) 1 else 2, modifier = Modifier.fillMaxWidth())
        }
    }
}

@Composable
private fun BigValue(text: String, color: Color) {
    // A bit smaller in portrait, where the details stack under it in a short tile.
    Text(text, fontSize = if (LocalStackDetails.current) 26.sp else 30.sp, fontWeight = FontWeight.SemiBold, color = color)
}

/**
 * The big number with its details. In landscape the details sit to the right,
 * bottom-aligned, leaving the tile's short height to the sparkline (stacked,
 * they were cut off on a 6.7" phone). In portrait they go underneath, since
 * side by side they were cut off instead (see [LocalStackDetails]).
 */
@Composable
private fun ValueRow(text: String, color: Color, details: @Composable () -> Unit = {}) {
    if (LocalStackDetails.current) {
        Column {
            BigValue(text, color)
            details()
        }
    } else {
        Row(verticalAlignment = Alignment.Bottom) {
            BigValue(text, color)
            Spacer(Modifier.width(12.dp))
            Box(Modifier.weight(1f).padding(bottom = 6.dp)) { details() }
        }
    }
}

@Composable
private fun CpuTile(stats: StatsMessage, history: StatsHistory, onClick: (() -> Unit)?, modifier: Modifier) {
    Tile(stringResource(R.string.tile_cpu), modifier, onClick = onClick) {
        ValueRow(Format.percent(stats.cpu.total), CpuColor) {
            CoreBars(stats.cpu.cores, CpuColor, Modifier.fillMaxWidth().height(26.dp))
        }
        Sparkline(history.cpu, CpuColor, Modifier.fillMaxWidth().weight(1f))
    }
}

@Composable
private fun GpuTile(stats: StatsMessage, history: StatsHistory, onClick: (() -> Unit)?, modifier: Modifier) {
    Tile(stringResource(R.string.tile_gpu), modifier, onClick = onClick) {
        val gpu = stats.gpu
        if (gpu == null) {
            Placeholder(stringResource(R.string.not_available))
        } else {
            ValueRow(Format.percent(gpu.utilization), GpuColor) {
                stats.power?.gpuWatts?.let { watts ->
                    Text(Format.watts(watts), style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
                }
            }
            Sparkline(history.gpu, GpuColor, Modifier.fillMaxWidth().weight(1f))
        }
    }
}

@Composable
private fun PowerTile(stats: StatsMessage, history: StatsHistory, onClick: (() -> Unit)?, modifier: Modifier) {
    val systemWatts = stats.power?.systemWatts
    val thermal = stats.thermal
    // macOS thermal pressure colors the chip temperature; nominal stays quiet.
    val chipColor = when (thermal?.state) {
        "fair" -> WarmColor
        "serious", "critical" -> HotColor
        else -> MaterialTheme.colorScheme.onSurfaceVariant
    }
    Tile(stringResource(R.string.tile_power), modifier, onClick = onClick) {
        ValueRow(systemWatts?.let(Format::watts) ?: "–", PowerColor) {
            Column {
                thermal?.socCelsius?.let {
                    Text(stringResource(R.string.temperature_chip, Format.celsius(it)),
                        style = MaterialTheme.typography.bodySmall, color = chipColor, maxLines = 1)
                }
                thermal?.ssdCelsius?.let {
                    Text(stringResource(R.string.temperature_ssd, Format.celsius(it)),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
                }
            }
        }
        if (systemWatts != null) {
            Sparkline(history.power, PowerColor, Modifier.fillMaxWidth().weight(1f), maxValue = null)
        }
    }
}

@Composable
private fun MemoryTile(stats: StatsMessage, history: StatsHistory, onClick: (() -> Unit)?, modifier: Modifier) {
    val memory = stats.memory
    Tile(stringResource(R.string.tile_memory), modifier, onClick = onClick) {
        ValueRow(Format.bytes(memory.usedBytes), MemoryColor) {
            Column {
                Text(stringResource(R.string.memory_of, Format.bytes(memory.totalBytes)), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
                Text(stringResource(R.string.memory_swap, Format.bytes(memory.swapUsedBytes)), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
            }
        }
        Sparkline(history.memory, MemoryColor, Modifier.fillMaxWidth().weight(1f))
    }
}

@Composable
private fun NetworkTile(stats: StatsMessage, history: StatsHistory, onClick: (() -> Unit)?, modifier: Modifier) {
    val network = stats.network
    Tile(stringResource(R.string.tile_network), modifier, onClick = onClick) {
        val down = @Composable {
            Column {
                Text(stringResource(R.string.network_down), style = MaterialTheme.typography.labelSmall, color = DownloadColor)
                Text(Format.bitsPerSecond(network.receivedBytesPerSecond),
                    fontSize = if (LocalStackDetails.current) 18.sp else 20.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
            }
        }
        val up = @Composable {
            Column {
                Text(stringResource(R.string.network_up), style = MaterialTheme.typography.labelSmall, color = UploadColor)
                Text(Format.bitsPerSecond(network.sentBytesPerSecond),
                    fontSize = if (LocalStackDetails.current) 18.sp else 20.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
            }
        }
        if (LocalStackDetails.current) {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) { down(); up() }
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) { down(); up() }
        }
        // Both lines share one auto scale so their heights compare honestly.
        val peak = ((history.download + history.upload).maxOrNull() ?: 0f).coerceAtLeast(1f)
        Box(Modifier.fillMaxWidth().weight(1f)) {
            Sparkline(history.download, DownloadColor, Modifier.fillMaxSize(), maxValue = peak)
            Sparkline(history.upload, UploadColor, Modifier.fillMaxSize(), maxValue = peak)
        }
    }
}

/** One line for the Disks tile's title row: running, failed, or how long ago the last backup was. */
@Composable
private fun TimeMachineStatus(tm: TimeMachineStats) {
    val now = System.currentTimeMillis()
    val lastMillis = tm.lastBackup?.let { (it * 1000).toLong() }
    val (text, color) = when {
        tm.running -> {
            val progress = tm.progress
            (if (progress != null) stringResource(R.string.tm_running, Format.percent(progress * 100))
            else stringResource(R.string.tm_running_unknown)) to MaterialTheme.colorScheme.primary
        }
        tm.failed -> stringResource(R.string.tm_failed) to HotColor
        lastMillis != null -> {
            val age = Format.age(now, lastMillis)
            val ago = when (age.unit) {
                Format.AgeUnit.NOW -> stringResource(R.string.tm_ago_now)
                Format.AgeUnit.MINUTES -> stringResource(R.string.tm_ago_minutes, age.value.toInt())
                Format.AgeUnit.HOURS -> stringResource(R.string.tm_ago_hours, age.value.toInt())
                Format.AgeUnit.DAYS -> stringResource(R.string.tm_ago_days, age.value.toInt())
            }
            stringResource(R.string.tm_backed_up, ago) to
                if (now - lastMillis > 24 * 3_600_000L) WarmColor else MaterialTheme.colorScheme.onSurfaceVariant
        }
        else -> return
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(Icons.Filled.History, contentDescription = null, tint = color, modifier = Modifier.size(14.dp))
        Spacer(Modifier.width(4.dp))
        Text(text, style = MaterialTheme.typography.labelMedium, color = color, maxLines = 1)
    }
}

@Composable
private fun DisksTile(stats: StatsMessage, columns: Int, modifier: Modifier) {
    val timeMachine = stats.timeMachine
    Tile(
        stringResource(R.string.tile_disks), modifier,
        trailing = timeMachine?.let { { TimeMachineStatus(it) } },
    ) {
        val perColumn = (stats.disks.size + columns - 1) / columns
        Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
        stats.disks.chunked(perColumn).forEach { group ->
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            group.forEach { disk ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(disk.name, style = MaterialTheme.typography.bodySmall,
                        modifier = Modifier.width(if (columns > 1) 96.dp else 110.dp),
                        maxLines = 1, overflow = TextOverflow.Ellipsis)
                    UsageBar(
                        fraction = if (disk.totalBytes > 0) disk.usedBytes.toFloat() / disk.totalBytes else 0f,
                        color = DiskColor,
                        modifier = Modifier.weight(1f),
                    )
                    Spacer(Modifier.width(8.dp))
                    Text(
                        stringResource(R.string.disk_free, Format.bytes(disk.totalBytes - disk.usedBytes)),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                    )
                }
            }
        }
        }
        }
    }
}

/**
 * The Mac's buttons. Hold one, then drag it to a new place: the others make room,
 * and the new order is saved on the Mac when the finger lifts.
 */
@Composable
private fun ActionsGrid(
    actions: List<ActionInfo>,
    feedback: Map<String, Boolean>,
    onRunAction: (String) -> Unit,
    onMoveActions: (List<String>) -> Unit,
    columns: Int,
    modifier: Modifier = Modifier,
) {
    if (actions.isEmpty()) {
        Placeholder(stringResource(R.string.no_actions), modifier)
        return
    }
    val gridState = rememberLazyGridState()
    val haptics = LocalHapticFeedback.current
    var order by remember(actions) { mutableStateOf(actions) }
    var draggedId by remember { mutableStateOf<String?>(null) }
    var dragOffset by remember { mutableStateOf(Offset.Zero) }
    // Where the dragged button will be once the grid has laid out the last swap.
    var expectedOffset by remember { mutableStateOf<IntOffset?>(null) }

    fun finish(save: Boolean) {
        val ids = order.map { it.id }
        if (save && ids != actions.map { it.id }) onMoveActions(ids) else order = actions
        draggedId = null
        dragOffset = Offset.Zero
        expectedOffset = null
    }

    fun move(from: Int, to: Int) {
        order = order.toMutableList().apply { add(to, removeAt(from)) }
        onMoveActions(order.map { it.id })
    }

    fun dragBy(delta: Offset) {
        val id = draggedId ?: return
        dragOffset += delta
        val items = gridState.layoutInfo.visibleItemsInfo
        val current = items.firstOrNull { it.key == id } ?: return
        if (expectedOffset != null && current.offset != expectedOffset) return
        expectedOffset = null
        val center = Offset(
            current.offset.x + current.size.width / 2f + dragOffset.x,
            current.offset.y + current.size.height / 2f + dragOffset.y,
        )
        val target = items.firstOrNull {
            it.key != id &&
                center.x >= it.offset.x && center.x <= it.offset.x + it.size.width &&
                center.y >= it.offset.y && center.y <= it.offset.y + it.size.height
        } ?: return
        val from = order.indexOfFirst { it.id == id }
        val to = order.indexOfFirst { it.id == target.key }
        if (from < 0 || to < 0) return
        order = order.toMutableList().apply { add(to, removeAt(from)) }
        // The button jumps to the target's slot: keep it under the finger.
        dragOffset += Offset((current.offset.x - target.offset.x).toFloat(), (current.offset.y - target.offset.y).toFloat())
        expectedOffset = target.offset
        haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
    }

    fun startAt(position: Offset) {
        val item = gridState.layoutInfo.visibleItemsInfo.firstOrNull {
            position.x >= it.offset.x && position.x <= it.offset.x + it.size.width &&
                position.y >= it.offset.y && position.y <= it.offset.y + it.size.height
        } ?: return
        draggedId = item.key as? String
        dragOffset = Offset.Zero
        expectedOffset = null
        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
    }

    // The gesture below starts once; these always reach the latest state.
    val onStart by rememberUpdatedState(::startAt)
    val onDrag by rememberUpdatedState(::dragBy)
    val onEnd by rememberUpdatedState(::finish)

    val moveEarlier = stringResource(R.string.action_move_earlier)
    val moveLater = stringResource(R.string.action_move_later)
    BoxWithConstraints(modifier) {
    // Shrink the buttons so every row shows without scrolling, down to a comfortable touch size.
    val rows = (order.size + columns - 1) / columns
    val buttonHeight = ((maxHeight - 8.dp * (rows - 1)) / rows).coerceIn(56.dp, 76.dp)
    LazyVerticalGrid(
        columns = GridCells.Fixed(columns),
        state = gridState,
        // Positions here are the grid's, which stay put while a button moves under the finger.
        modifier = Modifier.fillMaxSize().pointerInput(Unit) {
            detectDragGesturesAfterLongPress(
                onDragStart = { onStart(it) },
                onDrag = { change, amount ->
                    change.consume()
                    onDrag(amount)
                },
                onDragEnd = { onEnd(true) },
                onDragCancel = { onEnd(false) },
            )
        },
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        items(order, key = { it.id }) { action ->
            val dragging = action.id == draggedId
            val index = order.indexOf(action)
            ActionButton(
                action = action,
                feedback = feedback[action.id],
                onClick = { onRunAction(action.id) },
                lifted = dragging,
                modifier = Modifier
                    .height(buttonHeight)
                    .then(
                        if (dragging) {
                            Modifier.zIndex(1f).graphicsLayer {
                                translationX = dragOffset.x
                                translationY = dragOffset.y
                            }
                        } else {
                            Modifier.animateItem()
                        },
                    )
                    // TalkBack can't drag: the same move as two actions on each button.
                    .semantics {
                        customActions = listOfNotNull(
                            CustomAccessibilityAction(moveEarlier) { move(index, index - 1); true }
                                .takeIf { index > 0 },
                            CustomAccessibilityAction(moveLater) { move(index, index + 1); true }
                                .takeIf { index < order.lastIndex },
                        )
                    },
            )
        }
    }
    }
}
