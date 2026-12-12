package com.matguitarist.macdash.panel.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cable
import androidx.compose.material.icons.filled.Computer
import androidx.compose.material.icons.filled.QrCodeScanner
import androidx.compose.ui.platform.LocalContext
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import com.matguitarist.macdash.panel.data.PairingUri
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.matguitarist.macdash.panel.R
import com.matguitarist.macdash.panel.data.ConnectionSettings
import com.matguitarist.macdash.panel.data.ConnectionStatus
import com.matguitarist.macdash.panel.data.ConnectionTarget
import com.matguitarist.macdash.panel.data.DiscoveredMac
import com.matguitarist.macdash.panel.data.MacDiscovery

@Composable
fun ConnectScreen(
    status: ConnectionStatus,
    discovery: MacDiscovery,
    discoveredMacs: List<DiscoveredMac>,
    initialTarget: ConnectionTarget?,
    onConnect: (ConnectionTarget) -> Unit,
    onCancel: () -> Unit,
) {
    // Look for Macs only while this screen is visible (multicast costs battery).
    DisposableEffect(discovery) {
        discovery.start()
        onDispose { discovery.stop() }
    }

    var host by rememberSaveable { mutableStateOf(initialTarget?.takeUnless { it.isUsb }?.host ?: "") }
    var port by rememberSaveable { mutableStateOf((initialTarget?.port ?: ConnectionSettings.DEFAULT_PORT).toString()) }
    var token by rememberSaveable { mutableStateOf(initialTarget?.token ?: "") }
    var qrError by rememberSaveable { mutableStateOf<String?>(null) }
    val context = LocalContext.current
    val qrInvalidText = stringResource(R.string.connect_qr_invalid)
    val qrUnavailableText = stringResource(R.string.connect_qr_unavailable)
    val portNumber = port.toIntOrNull() ?: ConnectionSettings.DEFAULT_PORT
    val canConnectOverWifi = host.isNotBlank() && token.isNotBlank()
    val connectOverWifi = { if (canConnectOverWifi) onConnect(ConnectionTarget(host, portNumber, token)) }
    val scanQr: () -> Unit = {
        qrError = null
        val options = GmsBarcodeScannerOptions.Builder()
            .setBarcodeFormats(Barcode.FORMAT_QR_CODE)
            .enableAutoZoom()
            .build()
        GmsBarcodeScanning.getClient(context, options)
            .startScan()
            .addOnSuccessListener { barcode ->
                val parsed = barcode.rawValue?.let(PairingUri::parse)
                if (parsed != null) {
                    host = parsed.host
                    port = parsed.port.toString()
                    token = parsed.token.orEmpty()
                    onConnect(parsed)
                } else {
                    qrError = qrInvalidText
                }
            }
            .addOnFailureListener {
                qrError = qrUnavailableText
            }
        Unit
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            // The keyboard takes half the screen in landscape: keep the form above it.
            .imePadding()
            .verticalScroll(rememberScrollState())
            .padding(24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Column(Modifier.widthIn(max = 520.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Text(stringResource(R.string.app_name), style = MaterialTheme.typography.headlineMedium)

            StatusLine(status, onCancel)

            // USB
            Text(stringResource(R.string.connect_usb_title), style = MaterialTheme.typography.titleMedium)
            Text(
                stringResource(R.string.connect_usb_hint),
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Button(
                onClick = { onConnect(ConnectionTarget("127.0.0.1", portNumber, token = null)) },
                modifier = Modifier.fillMaxWidth(),
            ) {
                Icon(Icons.Filled.Cable, contentDescription = null)
                Spacer(Modifier.width(8.dp))
                Text(stringResource(R.string.connect_usb))
            }

            HorizontalDivider()

            // Wi-Fi
            Text(stringResource(R.string.connect_wifi_title), style = MaterialTheme.typography.titleMedium)
            Button(
                onClick = scanQr,
                modifier = Modifier.fillMaxWidth(),
            ) {
                Icon(Icons.Filled.QrCodeScanner, contentDescription = null)
                Spacer(Modifier.width(8.dp))
                Text(stringResource(R.string.connect_scan_qr))
            }
            qrError?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
            }
            if (discoveredMacs.isEmpty()) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp)
                    Spacer(Modifier.width(10.dp))
                    Text(stringResource(R.string.connect_searching), color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            } else {
                discoveredMacs.forEach { mac ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                host = mac.host
                                port = mac.port.toString()
                            }
                            .padding(vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(Icons.Filled.Computer, contentDescription = null)
                        Spacer(Modifier.width(12.dp))
                        Column {
                            Text(mac.name)
                            Text("${mac.host}:${mac.port}", style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(
                    value = host,
                    onValueChange = { host = it.trim() },
                    label = { Text(stringResource(R.string.connect_host)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
                    modifier = Modifier.weight(1f),
                )
                OutlinedTextField(
                    value = port,
                    onValueChange = { port = it.filter(Char::isDigit).take(5) },
                    label = { Text(stringResource(R.string.connect_port)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    modifier = Modifier.width(100.dp),
                )
            }
            OutlinedTextField(
                value = token,
                onValueChange = { token = it.uppercase().take(12) },
                label = { Text(stringResource(R.string.connect_code)) },
                singleLine = true,
                // The keyboard's action key connects: the button is often under the keyboard.
                keyboardOptions = KeyboardOptions(
                    capitalization = KeyboardCapitalization.Characters,
                    imeAction = ImeAction.Go,
                ),
                keyboardActions = KeyboardActions(onGo = { connectOverWifi() }),
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedButton(
                onClick = connectOverWifi,
                enabled = canConnectOverWifi,
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(stringResource(R.string.connect_wifi))
            }
        }
    }
}

@Composable
private fun StatusLine(status: ConnectionStatus, onCancel: () -> Unit) {
    val text = when (status) {
        ConnectionStatus.Idle -> return
        is ConnectionStatus.Connecting -> stringResource(R.string.status_connecting, status.target.url)
        is ConnectionStatus.Retrying -> stringResource(R.string.status_retrying, status.target.url,
            status.reason.ifBlank { stringResource(R.string.connection_closed) }, status.inSeconds)
        is ConnectionStatus.Connected -> stringResource(R.string.status_connected, status.hostName)
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(text, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.tertiary,
            modifier = Modifier.weight(1f))
        OutlinedButton(onClick = onCancel) { Text(stringResource(R.string.stop)) }
    }
}
