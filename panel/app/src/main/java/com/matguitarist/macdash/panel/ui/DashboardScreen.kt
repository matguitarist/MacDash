package com.matguitarist.macdash.panel.ui

import android.content.res.Configuration
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cable
import androidx.compose.material.icons.filled.LinkOff
import androidx.compose.material.icons.filled.Wifi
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
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.matguitarist.macdash.panel.data.ActionInfo
import com.matguitarist.macdash.panel.data.ConnectionStatus
import com.matguitarist.macdash.panel.data.HelloMessage
import com.matguitarist.macdash.panel.data.StatsMessage
import kotlinx.coroutines.delay
import java.text.DateFormat
import java.util.Date

private val CpuColor = Color(0xFF4FC3F7)
private val GpuColor = Color(0xFFBA68C8)
private val MemoryColor = Color(0xFF81C784)
private val DownloadColor = Color(0xFF4DB6AC)
private val UploadColor = Color(0xFFFFB74D)
private val DiskColor = Color(0xFF90A4AE)

@Composable
fun DashboardScreen(
    hello: HelloMessage,
    status: ConnectionStatus,
    stats: StatsMessage?,
    history: StatsHistory,
    actionFeedback: Map<String, Boolean>,
    onRunAction: (String) -> Unit,
    onDisconnect: () -> Unit,
) {
    val isLandscape = LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE

    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Header(hello, status, stats, onDisconnect)

        if (isLandscape) {
            Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                StatsGrid(stats, history, Modifier.weight(2f))
                ActionsGrid(hello.actions, actionFeedback, onRunAction, columns = 3, modifier = Modifier.weight(1f))
            }
        } else {
            StatsGrid(stats, history, Modifier.weight(1.4f))
            ActionsGrid(hello.actions, actionFeedback, onRunAction, columns = 4, modifier = Modifier.weight(1f))
        }
    }
}

@Composable
private fun Header(
    hello: HelloMessage,
    status: ConnectionStatus,
    stats: StatsMessage?,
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

    Row(verticalAlignment = Alignment.CenterVertically) {
        val (statusColor, statusIcon) = when (status) {
            is ConnectionStatus.Connected ->
                Color(0xFF66BB6A) to if (status.target.isUsb) Icons.Filled.Cable else Icons.Filled.Wifi
            else -> Color(0xFFFFA726) to Icons.Filled.LinkOff
        }
        Surface(shape = CircleShape, color = statusColor, modifier = Modifier.size(10.dp)) {}
        Spacer(Modifier.width(8.dp))
        Column(Modifier.weight(1f)) {
            Text(hello.hostName, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            val subtitle = when (status) {
                is ConnectionStatus.Connected -> stats?.network?.localAddress ?: "Connected"
                is ConnectionStatus.Retrying -> "Reconnecting in ${status.inSeconds}s · ${status.reason}"
                is ConnectionStatus.Connecting -> "Reconnecting…"
                ConnectionStatus.Idle -> "Disconnected"
            }
            Text(subtitle, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Icon(statusIcon, contentDescription = null, tint = statusColor, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(12.dp))
        Text(
            DateFormat.getTimeInstance(DateFormat.SHORT).format(now),
            fontSize = 22.sp,
            fontWeight = FontWeight.Light,
        )
        IconButton(onClick = onDisconnect) {
            Icon(Icons.Filled.LinkOff, contentDescription = "Disconnect",
                tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun StatsGrid(stats: StatsMessage?, history: StatsHistory, modifier: Modifier = Modifier) {
    if (stats == null) {
        Placeholder("Waiting for stats…", modifier)
        return
    }
    Column(modifier, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            CpuTile(stats, history, Modifier.weight(1f).fillMaxHeight())
            GpuTile(stats, history, Modifier.weight(1f).fillMaxHeight())
        }
        Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            MemoryTile(stats, history, Modifier.weight(1f).fillMaxHeight())
            NetworkTile(stats, history, Modifier.weight(1f).fillMaxHeight())
        }
        if (stats.disks.isNotEmpty()) DisksTile(stats, Modifier.fillMaxWidth())
    }
}

@Composable
private fun BigValue(text: String, color: Color) {
    Text(text, fontSize = 30.sp, fontWeight = FontWeight.SemiBold, color = color)
}

/**
 * The big number with its details to the right, bottom-aligned. Keeping the
 * details beside the value (not under it) leaves the tile's height to the
 * sparkline; stacked, they were cut off in landscape on a 6.7" phone.
 */
@Composable
private fun ValueRow(text: String, color: Color, trailing: @Composable () -> Unit = {}) {
    Row(verticalAlignment = Alignment.Bottom) {
        BigValue(text, color)
        Spacer(Modifier.width(12.dp))
        Box(Modifier.weight(1f).padding(bottom = 6.dp)) { trailing() }
    }
}

@Composable
private fun CpuTile(stats: StatsMessage, history: StatsHistory, modifier: Modifier) {
    Tile("CPU", modifier) {
        ValueRow(Format.percent(stats.cpu.total), CpuColor) {
            CoreBars(stats.cpu.cores, CpuColor, Modifier.fillMaxWidth().height(26.dp))
        }
        Sparkline(history.cpu, CpuColor, Modifier.fillMaxWidth().weight(1f))
    }
}

@Composable
private fun GpuTile(stats: StatsMessage, history: StatsHistory, modifier: Modifier) {
    Tile("GPU", modifier) {
        val gpu = stats.gpu
        if (gpu == null) {
            Placeholder("Not available")
        } else {
            BigValue(Format.percent(gpu.utilization), GpuColor)
            Sparkline(history.gpu, GpuColor, Modifier.fillMaxWidth().weight(1f))
        }
    }
}

@Composable
private fun MemoryTile(stats: StatsMessage, history: StatsHistory, modifier: Modifier) {
    val memory = stats.memory
    Tile("Memory", modifier) {
        ValueRow(Format.bytes(memory.usedBytes), MemoryColor) {
            Column {
                Text("of ${Format.bytes(memory.totalBytes)}", style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
                Text("swap ${Format.bytes(memory.swapUsedBytes)}", style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
            }
        }
        Sparkline(history.memory, MemoryColor, Modifier.fillMaxWidth().weight(1f))
    }
}

@Composable
private fun NetworkTile(stats: StatsMessage, history: StatsHistory, modifier: Modifier) {
    val network = stats.network
    Tile("Network", modifier) {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Column {
                Text("↓ down", style = MaterialTheme.typography.labelSmall, color = DownloadColor)
                Text(Format.bitsPerSecond(network.receivedBytesPerSecond),
                    fontSize = 20.sp, fontWeight = FontWeight.SemiBold)
            }
            Column {
                Text("↑ up", style = MaterialTheme.typography.labelSmall, color = UploadColor)
                Text(Format.bitsPerSecond(network.sentBytesPerSecond),
                    fontSize = 20.sp, fontWeight = FontWeight.SemiBold)
            }
        }
        // Both lines share one auto scale so their heights compare honestly.
        val peak = ((history.download + history.upload).maxOrNull() ?: 0f).coerceAtLeast(1f)
        Box(Modifier.fillMaxWidth().weight(1f)) {
            Sparkline(history.download, DownloadColor, Modifier.fillMaxSize(), maxValue = peak)
            Sparkline(history.upload, UploadColor, Modifier.fillMaxSize(), maxValue = peak)
        }
    }
}

@Composable
private fun DisksTile(stats: StatsMessage, modifier: Modifier) {
    Tile("Disks", modifier) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            stats.disks.forEach { disk ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(disk.name, style = MaterialTheme.typography.bodySmall, modifier = Modifier.width(110.dp),
                        maxLines = 1)
                    UsageBar(
                        fraction = if (disk.totalBytes > 0) disk.usedBytes.toFloat() / disk.totalBytes else 0f,
                        color = DiskColor,
                        modifier = Modifier.weight(1f),
                    )
                    Spacer(Modifier.width(8.dp))
                    Text(
                        "${Format.bytes(disk.totalBytes - disk.usedBytes)} free",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
    }
}

@Composable
private fun ActionsGrid(
    actions: List<ActionInfo>,
    feedback: Map<String, Boolean>,
    onRunAction: (String) -> Unit,
    columns: Int,
    modifier: Modifier = Modifier,
) {
    if (actions.isEmpty()) {
        Placeholder("No actions — edit actions.json on the Mac", modifier)
        return
    }
    LazyVerticalGrid(
        columns = GridCells.Fixed(columns),
        modifier = modifier,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        items(actions, key = { it.id }) { action ->
            ActionButton(
                action = action,
                feedback = feedback[action.id],
                onClick = { onRunAction(action.id) },
                modifier = Modifier.height(76.dp),
            )
        }
    }
}
