package com.matguitarist.macdash.panel.ui

import android.content.res.Configuration
import androidx.activity.compose.BackHandler
import androidx.annotation.StringRes
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.matguitarist.macdash.panel.R
import com.matguitarist.macdash.panel.data.DetailsMessage
import com.matguitarist.macdash.panel.data.ProcessUsage

/** The tiles that open a detail view; [wire] is the metric's name in the protocol. */
enum class DetailMetric(val wire: String, @param:StringRes val title: Int, val colors: List<Color>) {
    Cpu("cpu", R.string.tile_cpu, listOf(CpuColor)),
    Memory("memory", R.string.tile_memory, listOf(MemoryColor)),
    Gpu("gpu", R.string.tile_gpu, listOf(GpuColor)),
    Power("power", R.string.tile_power, listOf(PowerColor)),
    Network("network", R.string.tile_network, listOf(DownloadColor, UploadColor)),
}

private const val HOUR_MS = 3_600_000L

/** A tile, opened: its last hour, and the processes that use it most, each with a Quit button. */
@Composable
fun DetailScreen(
    metric: DetailMetric,
    details: DetailsMessage?,
    now: Long,
    onQuit: (ProcessUsage) -> Unit,
    onClose: () -> Unit,
    modifier: Modifier = Modifier,
) {
    BackHandler(onBack = onClose)
    var quitting by remember { mutableStateOf<ProcessUsage?>(null) }
    // An answer to the tile opened before this one is not this one's.
    val shown = details?.takeIf { it.metric == metric.wire }
    Column(modifier.fillMaxSize().padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PageTitle(stringResource(metric.title)) {
            IconButton(onClick = onClose) {
                Icon(Icons.Filled.Close, contentDescription = stringResource(R.string.detail_close))
            }
        }
        val processes = shown?.processes
        if (LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE) {
            Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                HistoryTile(metric, shown, now, Modifier.weight(1.2f).fillMaxHeight())
                if (processes != null) {
                    ProcessesTile(metric, processes, { quitting = it }, Modifier.weight(1f).fillMaxHeight())
                }
            }
        } else {
            HistoryTile(metric, shown, now, Modifier.fillMaxWidth().weight(1f))
            if (processes != null) {
                ProcessesTile(metric, processes, { quitting = it }, Modifier.fillMaxWidth().weight(1f))
            }
        }
    }
    quitting?.let { process ->
        AlertDialog(
            onDismissRequest = { quitting = null },
            title = { Text(stringResource(R.string.quit_title, process.name)) },
            text = { Text(stringResource(R.string.quit_text)) },
            confirmButton = {
                TextButton(onClick = {
                    quitting = null
                    onQuit(process)
                }) { Text(stringResource(R.string.quit_confirm), color = HotColor) }
            },
            dismissButton = {
                TextButton(onClick = { quitting = null }) { Text(stringResource(R.string.cancel)) }
            },
        )
    }
}

@Composable
private fun HistoryTile(metric: DetailMetric, details: DetailsMessage?, now: Long, modifier: Modifier) {
    Tile(stringResource(R.string.detail_last_hour), modifier) {
        if (details == null) {
            Placeholder(stringResource(R.string.waiting_stats))
            return@Tile
        }
        if (details.times.size < 2) {
            Placeholder(stringResource(R.string.detail_filling))
            return@Tile
        }
        // Percentages keep their full scale; the rest grows to its highest point.
        val percent = metric == DetailMetric.Cpu || metric == DetailMetric.Memory || metric == DetailMetric.Gpu
        val top = if (percent) 100.0 else (details.series.maxOf { it.maxOrNull() ?: 0.0 }).coerceAtLeast(1.0)
        val quiet = MaterialTheme.colorScheme.onSurfaceVariant
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(metricValue(metric, top), style = MaterialTheme.typography.labelSmall, color = quiet,
                modifier = Modifier.weight(1f))
            if (metric == DetailMetric.Network) {
                Text(stringResource(R.string.network_down), style = MaterialTheme.typography.labelSmall, color = DownloadColor)
                Text(stringResource(R.string.network_up), style = MaterialTheme.typography.labelSmall, color = UploadColor,
                    modifier = Modifier.padding(start = 12.dp))
            }
        }
        HistoryGraph(details, metric.colors, top, now, Modifier.fillMaxWidth().weight(1f).padding(vertical = 4.dp))
        Row {
            Text(stringResource(R.string.detail_hour_ago), style = MaterialTheme.typography.labelSmall, color = quiet,
                modifier = Modifier.weight(1f))
            Text(stringResource(R.string.detail_now), style = MaterialTheme.typography.labelSmall, color = quiet)
        }
    }
}

@Composable
private fun HistoryGraph(details: DetailsMessage, colors: List<Color>, top: Double, now: Long, modifier: Modifier) {
    val grid = MaterialTheme.colorScheme.surfaceVariant
    Canvas(modifier) {
        for (quarter in 0..4) {
            val y = size.height * quarter / 4
            drawLine(grid, Offset(0f, y), Offset(size.width, y), 1.dp.toPx())
        }
        val runs = PanelRules.graphRuns(details.times)
        details.series.forEachIndexed { line, values ->
            val color = colors.getOrElse(line) { colors.last() }
            fun point(index: Int) = Offset(
                x = size.width * (1f - (now - details.times[index]).toFloat() / HOUR_MS).coerceIn(0f, 1f),
                y = size.height * (1f - (values[index] / top).toFloat().coerceIn(0f, 1f)),
            )
            for (run in runs) {
                if (run.last >= values.size) continue
                if (run.first == run.last) {
                    drawCircle(color, 1.5.dp.toPx(), point(run.first))
                    continue
                }
                val path = Path().apply {
                    moveTo(point(run.first).x, point(run.first).y)
                    for (index in run.first + 1..run.last) lineTo(point(index).x, point(index).y)
                }
                drawPath(path, color, style = Stroke(2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            }
        }
    }
}

@Composable
private fun ProcessesTile(
    metric: DetailMetric,
    processes: List<ProcessUsage>,
    onQuit: (ProcessUsage) -> Unit,
    modifier: Modifier,
) {
    val title = if (metric == DetailMetric.Power) R.string.detail_energy else R.string.detail_processes
    Tile(stringResource(title), modifier) {
        LazyColumn {
            items(processes, key = { it.id }) { process ->
                Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(process.name, style = MaterialTheme.typography.bodyLarge, maxLines = 1,
                        overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                    Text(processValue(metric, process.value), style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1,
                        modifier = Modifier.padding(horizontal = 8.dp))
                    // The same width with or without the button, so the numbers line up.
                    Box(Modifier.heightIn(min = 48.dp).padding(start = if (process.canQuit) 0.dp else 48.dp)) {
                        if (process.canQuit) {
                            IconButton(onClick = { onQuit(process) }) {
                                Icon(Icons.Filled.Close, tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                    contentDescription = stringResource(R.string.quit_process, process.name))
                            }
                        }
                    }
                }
            }
        }
    }
}

private fun metricValue(metric: DetailMetric, value: Double): String = when (metric) {
    DetailMetric.Cpu, DetailMetric.Memory, DetailMetric.Gpu -> Format.percent(value)
    DetailMetric.Power -> Format.watts(value)
    DetailMetric.Network -> Format.bitsPerSecond(value.toLong())
}

private fun processValue(metric: DetailMetric, value: Double): String = when (metric) {
    DetailMetric.Memory -> Format.bytes(value.toLong())
    DetailMetric.Power -> Format.number(value)
    else -> Format.percent(value)
}
