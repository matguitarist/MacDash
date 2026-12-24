package com.matguitarist.macdash.panel.ui

import android.content.res.Configuration
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.VolumeOff
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.Coffee
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Mic
import androidx.compose.material.icons.filled.MicOff
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.material3.Icon
import androidx.compose.material3.IconToggleButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.matguitarist.macdash.panel.R
import com.matguitarist.macdash.panel.data.ControlsStats

private val MutedColor = Color(0xFFEF5350)

/** What the Controls page asks the Mac to do. */
class ControlsCallbacks(
    val onOutput: (String) -> Unit,
    val onVolume: (Double) -> Unit,
    val onMute: (Boolean) -> Unit,
    val onMicrophoneMute: (Boolean) -> Unit,
    val onKeepAwake: (Boolean) -> Unit,
    val onLock: () -> Unit,
    val onSleepDisplays: () -> Unit,
    val onAlertSettings: () -> Unit,
)

/** Fourth page: sound output and volume, the microphone, and the Mac's power. */
@Composable
fun ControlsScreen(controls: ControlsStats?, callbacks: ControlsCallbacks, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxSize().padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PageTitle(stringResource(R.string.controls_title))
        if (controls == null) {
            Placeholder(stringResource(R.string.controls_needs_agent))
            return@Column
        }
        if (LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE) {
            Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                SoundTile(controls, callbacks, Modifier.weight(1.3f).fillMaxHeight())
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    MicrophoneTile(controls, callbacks, Modifier.fillMaxWidth())
                    MacTile(controls, callbacks, Modifier.fillMaxWidth().weight(1f))
                }
            }
        } else {
            SoundTile(controls, callbacks, Modifier.fillMaxWidth().weight(1f))
            MicrophoneTile(controls, callbacks, Modifier.fillMaxWidth())
            MacTile(controls, callbacks, Modifier.fillMaxWidth())
        }
    }
}

@Composable
private fun SoundTile(controls: ControlsStats, callbacks: ControlsCallbacks, modifier: Modifier) {
    Tile(stringResource(R.string.controls_sound), modifier) {
        val volume = controls.volume
        val muted = controls.muted == true
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconToggleButton(checked = muted, onCheckedChange = callbacks.onMute, enabled = controls.muted != null) {
                Icon(
                    if (muted) Icons.AutoMirrored.Filled.VolumeOff else Icons.AutoMirrored.Filled.VolumeUp,
                    contentDescription = stringResource(if (muted) R.string.controls_unmute else R.string.controls_mute),
                    tint = when {
                        controls.muted == null -> MaterialTheme.colorScheme.onSurfaceVariant
                        muted -> MutedColor
                        else -> MaterialTheme.colorScheme.primary
                    },
                )
            }
            if (volume == null) {
                Text(stringResource(R.string.controls_fixed_volume), style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(start = 8.dp))
            } else {
                // While a finger is on the slider it shows the finger, not the Mac's last reading.
                var dragging by remember { mutableStateOf<Float?>(null) }
                val shown = dragging ?: volume.toFloat()
                val volumeLabel = stringResource(R.string.controls_volume)
                Slider(
                    value = shown,
                    onValueChange = {
                        dragging = it
                        callbacks.onVolume(it.toDouble())
                    },
                    onValueChangeFinished = { dragging = null },
                    modifier = Modifier.weight(1f).padding(horizontal = 8.dp)
                        .then(Modifier.semanticsLabel(volumeLabel)),
                )
                Text(Format.percent(shown * 100.0), style = MaterialTheme.typography.titleMedium,
                    modifier = Modifier.width(56.dp), maxLines = 1)
            }
        }
        Spacer(Modifier.height(4.dp))
        Text(stringResource(R.string.controls_output), style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
        // The current output stays in view, even far down a long list (virtual devices add up).
        val listState = rememberLazyListState()
        val selectedIndex = controls.outputs.indexOfFirst { it.id == controls.output }
        LaunchedEffect(selectedIndex) {
            if (selectedIndex >= 0 && listState.layoutInfo.visibleItemsInfo.none { it.index == selectedIndex }) {
                listState.animateScrollToItem(selectedIndex)
            }
        }
        LazyColumn(Modifier.fillMaxWidth().weight(1f), state = listState) {
            items(controls.outputs, key = { it.id }) { device ->
                val selected = device.id == controls.output
                Row(
                    Modifier.fillMaxWidth()
                        .selectable(selected = selected, role = Role.RadioButton) { callbacks.onOutput(device.id) }
                        .padding(vertical = 2.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    RadioButton(selected = selected, onClick = null, modifier = Modifier.padding(12.dp))
                    Text(device.name, style = MaterialTheme.typography.bodyLarge, maxLines = 1,
                        overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
}

@Composable
private fun MicrophoneTile(controls: ControlsStats, callbacks: ControlsCallbacks, modifier: Modifier) {
    Tile(stringResource(R.string.controls_microphone), modifier) {
        val name = controls.microphone
        if (name == null) {
            Text(stringResource(R.string.controls_no_microphone), color = MaterialTheme.colorScheme.onSurfaceVariant)
            return@Tile
        }
        val muted = controls.microphoneMuted == true
        // One big switch: red and crossed out while muted, so it reads from across the desk.
        Surface(
            shape = RoundedCornerShape(12.dp),
            color = if (muted) MutedColor.copy(alpha = 0.22f) else MaterialTheme.colorScheme.surfaceVariant,
            modifier = Modifier.fillMaxWidth()
                .toggleable(value = muted, role = Role.Switch) { callbacks.onMicrophoneMute(it) },
        ) {
            Row(Modifier.padding(horizontal = 16.dp, vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(if (muted) Icons.Filled.MicOff else Icons.Filled.Mic, contentDescription = null,
                    tint = if (muted) MutedColor else MaterialTheme.colorScheme.onSurface, modifier = Modifier.size(28.dp))
                Spacer(Modifier.width(12.dp))
                Column {
                    Text(stringResource(if (muted) R.string.controls_microphone_muted else R.string.controls_microphone_on),
                        style = MaterialTheme.typography.titleMedium,
                        color = if (muted) MutedColor else MaterialTheme.colorScheme.onSurface)
                    Text(name, style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
}

@Composable
private fun MacTile(controls: ControlsStats, callbacks: ControlsCallbacks, modifier: Modifier) {
    Tile(stringResource(R.string.controls_mac), modifier) {
        Row(
            Modifier.fillMaxWidth()
                .toggleable(value = controls.keepAwake, role = Role.Switch) { callbacks.onKeepAwake(it) }
                .padding(vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(Icons.Filled.Coffee, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(stringResource(R.string.controls_keep_awake), style = MaterialTheme.typography.bodyLarge)
                Text(stringResource(R.string.controls_keep_awake_hint), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Switch(checked = controls.keepAwake, onCheckedChange = null)
        }
        Spacer(Modifier.height(8.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            CommandButton(Icons.Filled.Lock, stringResource(R.string.controls_lock), callbacks.onLock, Modifier.weight(1f))
            CommandButton(Icons.Filled.Bedtime, stringResource(R.string.controls_sleep_displays),
                callbacks.onSleepDisplays, Modifier.weight(1f))
        }
        Spacer(Modifier.height(8.dp))
        CommandButton(Icons.Filled.Notifications, stringResource(R.string.alerts_button), callbacks.onAlertSettings,
            Modifier.fillMaxWidth())
    }
}

@Composable
private fun CommandButton(icon: ImageVector, label: String, onClick: () -> Unit, modifier: Modifier) {
    FilledTonalButton(
        onClick = onClick,
        modifier = modifier.height(52.dp),
        // Narrower than the default 24 dp, so "Écrans en veille" fits beside its icon.
        contentPadding = PaddingValues(horizontal = 12.dp),
        colors = ButtonDefaults.filledTonalButtonColors(
            containerColor = MaterialTheme.colorScheme.surfaceVariant,
            contentColor = MaterialTheme.colorScheme.onSurface,
        ),
    ) {
        Icon(icon, contentDescription = null, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(8.dp))
        Text(label, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

private fun Modifier.semanticsLabel(label: String): Modifier =
    this.then(Modifier.semantics { contentDescription = label })
