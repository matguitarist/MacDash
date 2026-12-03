package com.matguitarist.macdash.panel

import android.os.Bundle
import android.view.MotionEvent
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
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.layout.offset
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarResult
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import androidx.compose.runtime.rememberCoroutineScope
import com.matguitarist.macdash.panel.ui.ClaudeAlertBanner
import com.matguitarist.macdash.panel.ui.ControlsCallbacks
import com.matguitarist.macdash.panel.ui.ControlsScreen
import com.matguitarist.macdash.panel.ui.PanelRules
import com.matguitarist.macdash.panel.ui.RestScreen
import com.matguitarist.macdash.panel.ui.TodayScreen
import com.matguitarist.macdash.panel.ui.ClaudeScreen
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

    /** True from a touch that woke the resting screen until that finger lifts: the tap only wakes. */
    private var swallowingTouch = false

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN) swallowingTouch = viewModel.onTouch()
        val swallow = swallowingTouch
        if (event.actionMasked == MotionEvent.ACTION_UP || event.actionMasked == MotionEvent.ACTION_CANCEL) {
            swallowingTouch = false
        }
        return if (swallow) true else super.dispatchTouchEvent(event)
    }

    /** Nearly black while resting; the phone's own brightness otherwise. */
    fun setResting(resting: Boolean) {
        window.attributes = window.attributes.apply {
            screenBrightness = if (resting) 0.01f else WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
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

    val alerts by viewModel.claudeAlerts.collectAsStateWithLifecycle()
    val chimeOn by viewModel.chimeOn.collectAsStateWithLifecycle()
    val doneTasks by viewModel.doneTasks.collectAsStateWithLifecycle()
    val resting by viewModel.resting.collectAsStateWithLifecycle()

    val snackbarHostState = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    LaunchedEffect(Unit) {
        viewModel.messages.collect { snackbarHostState.showSnackbar(it) }
    }
    // "Completed: <task>" with Undo, which reopens it in Thimble.
    val completedText = stringResource(R.string.today_completed)
    val undoText = stringResource(R.string.today_undo)
    LaunchedEffect(Unit) {
        viewModel.completed.collect { task ->
            scope.launch {
                val result = snackbarHostState.showSnackbar(completedText.format(task.title), undoText,
                    duration = SnackbarDuration.Long)
                if (result == SnackbarResult.ActionPerformed) viewModel.reopenTask(task)
            }
        }
    }

    val activity = LocalContext.current as? MainActivity
    LaunchedEffect(resting) { activity?.setResting(resting) }

    // Every few minutes the pages move by a couple of dp, so the labels and the
    // header never burn into the same pixels.
    var shiftStep by remember { mutableStateOf(0) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(3 * 60_000L)
            shiftStep = (shiftStep + 1) % PanelRules.shiftSteps.size
        }
    }
    val (shiftX, shiftY) = PanelRules.shiftSteps[shiftStep]

    Scaffold(
        snackbarHost = { SnackbarHost(snackbarHostState) },
        containerColor = MaterialTheme.colorScheme.background,
    ) { padding ->
        val currentHello = hello
        val contentModifier = Modifier.fillMaxSize().padding(padding)
        if (currentHello != null) {
            // Keep showing the last data while reconnecting instead of jumping screens.
            // Swipe between the dashboard and the Claude page.
            val pagerState = rememberPagerState(pageCount = { PAGE_COUNT })
            Box(contentModifier) {
                HorizontalPager(state = pagerState, modifier = Modifier.fillMaxSize().offset(shiftX.dp, shiftY.dp)) { page ->
                    when (page) {
                        0 -> DashboardScreen(
                            hello = currentHello,
                            status = status,
                            stats = stats,
                            history = history,
                            actionFeedback = feedback,
                            onRunAction = viewModel::runAction,
                            onMoveActions = viewModel::moveActions,
                            onDisconnect = viewModel::disconnect,
                        )
                        1 -> ClaudeScreen(
                            claude = stats?.claude,
                            now = stats?.timestamp ?: System.currentTimeMillis(),
                            chimeOn = chimeOn,
                            onChime = viewModel::setChime,
                            onFocusSession = viewModel::focusSession,
                        )
                        2 -> TodayScreen(
                            tasks = stats?.tasks,
                            done = doneTasks,
                            problemText = viewModel::agentText,
                            onComplete = viewModel::completeTask,
                        )
                        else -> ControlsScreen(
                            controls = stats?.controls,
                            callbacks = remember(viewModel) {
                                ControlsCallbacks(
                                    onOutput = viewModel::setOutput,
                                    onVolume = viewModel::setVolume,
                                    onMute = viewModel::setMuted,
                                    onMicrophoneMute = viewModel::setMicrophoneMuted,
                                    onKeepAwake = viewModel::setKeepAwake,
                                    onLock = viewModel::lockScreen,
                                    onSleepDisplays = viewModel::sleepDisplays,
                                )
                            },
                        )
                    }
                }
                PageDots(pagerState.currentPage, PAGE_COUNT, Modifier.align(Alignment.BottomCenter).padding(bottom = 4.dp))

                // The newest session that handed the turn back, over every page.
                val sessions = stats?.claude?.sessions.orEmpty()
                val alerted = alerts.mapNotNull { id -> sessions.firstOrNull { it.id == id } }
                alerted.firstOrNull()?.let { session ->
                    ClaudeAlertBanner(
                        session = session,
                        others = alerted.size - 1,
                        onOpen = { viewModel.focusSession(session.id) },
                        onDismiss = { viewModel.dismissAlert(session.id) },
                        modifier = Modifier.align(Alignment.TopCenter).padding(top = 8.dp, start = 12.dp, end = 12.dp),
                    )
                }

                if (resting) {
                    RestScreen(waitingSessions = sessions.count { it.state == "waiting" })
                }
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

/** Dashboard, Claude, Today, Controls. */
private const val PAGE_COUNT = 4

/** Which page is showing, as small dots. */
@Composable
private fun PageDots(current: Int, count: Int, modifier: Modifier = Modifier) {
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        repeat(count) { index ->
            val color = if (index == current) MaterialTheme.colorScheme.onSurface
            else MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.4f)
            Box(Modifier.size(6.dp).clip(CircleShape).background(color))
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
