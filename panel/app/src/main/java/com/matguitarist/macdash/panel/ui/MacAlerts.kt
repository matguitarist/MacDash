package com.matguitarist.macdash.panel.ui

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.matguitarist.macdash.panel.R
import com.matguitarist.macdash.panel.data.MacAlert

/** "Macintosh HD is almost full: 8% free", in the phone's language. */
@Composable
fun alertText(alert: MacAlert): String {
    val value = alert.value
    return when (AlertKind.of(alert)) {
        AlertKind.Heat -> if (value == null) stringResource(R.string.alert_heat)
            else stringResource(R.string.alert_heat_at, Format.celsius(value))
        AlertKind.Disk -> stringResource(R.string.alert_disk, alert.name.orEmpty(), Format.percent(value ?: 0.0))
        AlertKind.Swap -> stringResource(R.string.alert_swap, Format.bytes((value ?: 0.0).toLong()))
        AlertKind.Backup, null -> stringResource(R.string.alert_backup)
    }
}

/** Across the top of every page while something on the Mac needs a look; × hides it until it happens again. */
@Composable
fun MacAlertBanner(alert: MacAlert, others: Int, onDismiss: () -> Unit, modifier: Modifier = Modifier) {
    Surface(
        shape = RoundedCornerShape(16.dp),
        color = Color(0xFF3A1A1A),
        shadowElevation = 6.dp,
        modifier = modifier.widthIn(max = 560.dp),
    ) {
        Row(Modifier.padding(start = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.Warning, contentDescription = null, tint = HotColor)
            Spacer(Modifier.width(12.dp))
            Text(
                listOfNotNull(alertText(alert), if (others > 0) pluralStringResource(R.plurals.alert_others, others, others) else null)
                    .joinToString(" · "),
                style = MaterialTheme.typography.titleMedium,
                color = HotColor,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false),
            )
            IconButton(onClick = onDismiss) {
                Icon(Icons.Filled.Close, contentDescription = stringResource(R.string.alert_dismiss),
                    tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@StringRes
private fun title(kind: AlertKind): Int = when (kind) {
    AlertKind.Heat -> R.string.alerts_heat
    AlertKind.Disk -> R.string.alerts_disk
    AlertKind.Swap -> R.string.alerts_swap
    AlertKind.Backup -> R.string.alerts_backup
}

/** Which alerts this phone shows, opened from the Controls page. */
@Composable
fun AlertSettingsDialog(off: Set<AlertKind>, onChange: (AlertKind, Boolean) -> Unit, onClose: () -> Unit) {
    AlertDialog(
        onDismissRequest = onClose,
        title = { Text(stringResource(R.string.alerts_title)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                AlertKind.entries.forEach { kind ->
                    val on = kind !in off
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 48.dp)
                            .toggleable(value = on, role = Role.Switch) { onChange(kind, it) },
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(stringResource(title(kind)), style = MaterialTheme.typography.bodyLarge,
                            modifier = Modifier.weight(1f).padding(end = 12.dp))
                        Switch(checked = on, onCheckedChange = null)
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onClose) { Text(stringResource(R.string.done)) } },
    )
}
