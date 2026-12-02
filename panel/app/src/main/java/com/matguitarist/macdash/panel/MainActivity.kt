package com.matguitarist.macdash.panel

import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.matguitarist.macdash.panel.ui.ConnectScreen
import com.matguitarist.macdash.panel.ui.DashboardScreen
import com.matguitarist.macdash.panel.ui.PanelViewModel

class MainActivity : ComponentActivity() {

    private val viewModel: PanelViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)

        // A desk panel should never sleep while the app is in front.
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        hideSystemBars()

        setContent {
            PanelTheme {
                PanelApp(viewModel)
            }
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) hideSystemBars() // bars come back after dialogs / notifications
    }

    private fun hideSystemBars() {
        WindowCompat.getInsetsController(window, window.decorView).apply {
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            hide(WindowInsetsCompat.Type.systemBars())
        }
    }
}

@Composable
private fun PanelApp(viewModel: PanelViewModel) {
    val status by viewModel.client.status.collectAsStateWithLifecycle()
    val hello by viewModel.client.hello.collectAsStateWithLifecycle()
    val stats by viewModel.client.stats.collectAsStateWithLifecycle()
    val history by viewModel.history.collectAsStateWithLifecycle()
    val feedback by viewModel.actionFeedback.collectAsStateWithLifecycle()
    val discoveredMacs by viewModel.discovery.macs.collectAsStateWithLifecycle()

    val snackbarHostState = remember { SnackbarHostState() }
    LaunchedEffect(Unit) {
        viewModel.messages.collect { snackbarHostState.showSnackbar(it) }
    }

    Scaffold(
        snackbarHost = { SnackbarHost(snackbarHostState) },
        containerColor = MaterialTheme.colorScheme.background,
    ) { padding ->
        val currentHello = hello
        val contentModifier = Modifier.fillMaxSize().padding(padding)
        if (currentHello != null) {
            // Keep showing the last data while reconnecting instead of jumping screens.
            Box(contentModifier) {
                DashboardScreen(
                    hello = currentHello,
                    status = status,
                    stats = stats,
                    history = history,
                    actionFeedback = feedback,
                    onRunAction = viewModel::runAction,
                    onDisconnect = viewModel::disconnect,
                )
            }
        } else {
            Box(contentModifier) {
                ConnectScreen(
                    status = status,
                    discovery = viewModel.discovery,
                    discoveredMacs = discoveredMacs,
                    initialTarget = viewModel.savedTarget,
                    onConnect = viewModel::connect,
                    onCancel = viewModel::disconnect,
                )
            }
        }
    }
}

@Composable
private fun PanelTheme(content: @Composable () -> Unit) {
    // Always dark: easier on the eyes on a desk, and black pixels are off on OLED.
    val colors = darkColorScheme(
        primary = Color(0xFF4FC3F7),
        tertiary = Color(0xFFFFB74D),
        background = Color.Black,
        surface = Color(0xFF14181F),
        surfaceVariant = Color(0xFF242B36),
        onSurfaceVariant = Color(0xFF9AA4B2),
    )
    MaterialTheme(colorScheme = colors, content = content)
}
