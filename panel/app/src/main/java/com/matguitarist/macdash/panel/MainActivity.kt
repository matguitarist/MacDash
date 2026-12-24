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
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.border
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Palette
import androidx.compose.material3.Icon
import com.matguitarist.macdash.panel.data.ConnectionSettings
import io.github.matguitarist.androidlib.glass.GlassBackdropPreset
import io.github.matguitarist.androidlib.glass.GlassPlatter
import io.github.matguitarist.androidlib.glass.LocalGlassStrength
import io.github.matguitarist.androidlib.glass.LocalTiltLight
import io.github.matguitarist.androidlib.glass.WallpaperCopy
import io.github.matguitarist.androidlib.glass.ambientGlassBackdrop
import io.github.matguitarist.androidlib.glass.rememberTiltLight
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.layout.offset
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarResult
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import androidx.compose.runtime.rememberCoroutineScope
import com.matguitarist.macdash.panel.data.ClaudeLimitWindow
import com.matguitarist.macdash.panel.ui.AlertSettingsDialog
import com.matguitarist.macdash.panel.ui.ClaudeAlertBanner
import com.matguitarist.macdash.panel.ui.DetailScreen
import com.matguitarist.macdash.panel.ui.MacAlertBanner
import com.matguitarist.macdash.panel.ui.ControlsCallbacks
import com.matguitarist.macdash.panel.ui.ControlsScreen
import com.matguitarist.macdash.panel.ui.LimitHighColor
import com.matguitarist.macdash.panel.ui.PageDotStatus
import com.matguitarist.macdash.panel.ui.PanelPage
import com.matguitarist.macdash.panel.ui.PanelRules
import com.matguitarist.macdash.panel.ui.RestScreen
import com.matguitarist.macdash.panel.ui.TodayScreen
import com.matguitarist.macdash.panel.ui.ClaudeScreen
import com.matguitarist.macdash.panel.ui.ConnectScreen
import com.matguitarist.macdash.panel.ui.DashboardScreen
import com.matguitarist.macdash.panel.ui.GeminiScreen
import com.matguitarist.macdash.panel.ui.PanelViewModel
import com.matguitarist.macdash.panel.ui.WaitingColor
import com.matguitarist.macdash.panel.ui.WorkingColor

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

    override fun onStart() {
        super.onStart()
        viewModel.onShown()
    }

    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations) viewModel.onHidden()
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
    val geminiAlerts by viewModel.geminiAlerts.collectAsStateWithLifecycle()
    val chimeOn by viewModel.chimeOn.collectAsStateWithLifecycle()
    val doneTasks by viewModel.doneTasks.collectAsStateWithLifecycle()
    val resting by viewModel.resting.collectAsStateWithLifecycle()
    val macAlerts by viewModel.macAlerts.collectAsStateWithLifecycle()
    val alertsOff by viewModel.alertsOff.collectAsStateWithLifecycle()
    val openDetail by viewModel.openDetail.collectAsStateWithLifecycle()
    val details by viewModel.client.details.collectAsStateWithLifecycle()
    var choosingAlerts by remember { mutableStateOf(false) }

    val snackbarHostState = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    LaunchedEffect(Unit) {
        viewModel.messages.collect { snackbarHostState.showSnackbar(it) }
    }
    // "Completed: <task>" with Undo, which reopens it in Slipway.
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

    val appContext = LocalContext.current
    val settings = remember(appContext) { ConnectionSettings(appContext) }
    var preset by remember { mutableStateOf(GlassBackdropPreset.fromId(settings.loadBackdropId())) }
    var pickingColor by remember { mutableStateOf(false) }
    val backdrop = remember(preset) { ambientGlassBackdrop(preset) }
    val backdropPan = remember { mutableStateOf(0.5f) }
    val tiltLight = rememberTiltLight()

    CompositionLocalProvider(
        LocalTiltLight provides tiltLight,
        LocalGlassStrength provides 0.42f,
        LocalPanelBackdrop provides PanelBackdrop(backdrop) { backdropPan.value },
    ) {
    Box(Modifier.fillMaxSize()) {
        WallpaperCopy(backdrop, wallpaperX = { backdropPan.value }, modifier = Modifier.fillMaxSize())
        Scaffold(
            snackbarHost = { SnackbarHost(snackbarHostState) },
            containerColor = Color.Transparent,
            contentColor = MaterialTheme.colorScheme.onBackground,
        ) { padding ->
        val currentHello = hello
        val contentModifier = Modifier.fillMaxSize().padding(padding)
        if (currentHello != null) {
            val pages = remember(stats?.claude != null, stats?.gemini != null, stats?.tasks?.problem) {
                PanelRules.visiblePages(stats)
            }
            val pagerState = rememberPagerState(pageCount = { pages.size })
            // Followed outside composition: read here, each frame of a swipe recomposed every page.
            LaunchedEffect(pagerState, pages.size) {
                snapshotFlow { pagerState.currentPage + pagerState.currentPageOffsetFraction }.collect { position ->
                    backdropPan.value = if (pages.size <= 1) 0.5f else (position / (pages.size - 1)).coerceIn(0f, 1f)
                }
            }
            val now = stats?.timestamp ?: System.currentTimeMillis()
            val claudeStatus = stats?.claude?.let { claude ->
                PanelRules.sessionPageStatus(
                    states = claude.sessions.map { it.state },
                    windows = listOf(
                        claude.limits?.fiveHour to ClaudeLimitWindow.FIVE_HOURS_MS,
                        claude.limits?.week to ClaudeLimitWindow.WEEK_MS,
                    ),
                    now = now,
                )
            } ?: PageDotStatus.None
            val geminiStatus = stats?.gemini?.let { gemini ->
                PanelRules.sessionPageStatus(
                    states = gemini.sessions.map { it.state },
                    windows = gemini.limits?.groups.orEmpty().flatMap { group ->
                        listOf(
                            group.fiveHour to ClaudeLimitWindow.FIVE_HOURS_MS,
                            group.week to ClaudeLimitWindow.WEEK_MS,
                        )
                    },
                    now = now,
                )
            } ?: PageDotStatus.None

            Box(contentModifier) {
                Column(Modifier.fillMaxSize().offset(shiftX.dp, shiftY.dp)) {
                    val metric = openDetail
                    if (metric != null) {
                        DetailScreen(
                            metric = metric,
                            details = details,
                            now = now,
                            onQuit = viewModel::quitProcess,
                            onClose = viewModel::closeDetails,
                        )
                        return@Column
                    }
                    HorizontalPager(state = pagerState, modifier = Modifier.fillMaxWidth().weight(1f)) { index ->
                        when (pages.getOrElse(index) { PanelPage.Dashboard }) {
                            PanelPage.Dashboard -> DashboardScreen(
                                hello = currentHello,
                                status = status,
                                stats = stats,
                                history = history,
                                actionFeedback = feedback,
                                onRunAction = viewModel::runAction,
                                onMoveActions = viewModel::moveActions,
                                onMediaPlayPause = viewModel::mediaPlayPause,
                                onMediaPrevious = viewModel::mediaPrevious,
                                onMediaNext = viewModel::mediaNext,
                                onDisconnect = viewModel::disconnect,
                                onOpenDetails = if (currentHello.isAtLeast(0, 8)) viewModel::openDetails else null,
                            )
                            PanelPage.Claude -> ClaudeScreen(
                                claude = stats?.claude,
                                now = now,
                                chimeOn = chimeOn,
                                onChime = viewModel::setChime,
                                onFocusSession = viewModel::focusSession,
                            )
                            PanelPage.Gemini -> GeminiScreen(
                                gemini = stats?.gemini,
                                now = now,
                                chimeOn = chimeOn,
                                onChime = viewModel::setChime,
                                onFocusSession = viewModel::focusSession,
                            )
                            PanelPage.Today -> TodayScreen(
                                tasks = stats?.tasks,
                                done = doneTasks,
                                problemText = viewModel::agentText,
                                onComplete = viewModel::completeTask,
                            )
                            PanelPage.Controls -> ControlsScreen(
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
                                        onAlertSettings = { choosingAlerts = true },
                                    )
                                },
                            )
                        }
                    }
                    AnimatedVisibility(
                        visible = pickingColor,
                        modifier = Modifier.align(Alignment.CenterHorizontally).padding(bottom = 6.dp),
                    ) {
                        BackdropColorPicker(
                            selected = preset,
                            onSelect = { chosen ->
                                preset = chosen
                                settings.saveBackdropId(chosen.id)
                                pickingColor = false
                            },
                        )
                    }
                    PageStrip(
                        pages = pages,
                        current = pagerState.currentPage,
                        statusFor = { page ->
                            when (page) {
                                PanelPage.Claude -> claudeStatus
                                PanelPage.Gemini -> geminiStatus
                                else -> PageDotStatus.None
                            }
                        },
                        onSelect = { target -> scope.launch { pagerState.animateScrollToPage(target) } },
                        colorPickerOpen = pickingColor,
                        onToggleColorPicker = { pickingColor = !pickingColor },
                        modifier = Modifier.align(Alignment.CenterHorizontally).padding(bottom = 4.dp),
                    )
                }

                // The newest session that handed the turn back, over every page.
                val claudeSessions = stats?.claude?.sessions.orEmpty()
                val geminiSessions = stats?.gemini?.sessions.orEmpty()
                val alerted = alerts.mapNotNull { id ->
                    claudeSessions.firstOrNull { it.id == id }?.let { Triple(it.id, it.title, it.project) }
                } + geminiAlerts.mapNotNull { id ->
                    geminiSessions.firstOrNull { it.id == id }?.let { Triple(it.id, it.title, it.project) }
                }
                Column(
                    // At the bottom over a tile's details, whose Close button is at the top.
                    Modifier.align(if (openDetail == null) Alignment.TopCenter else Alignment.BottomCenter)
                        .padding(vertical = 8.dp, horizontal = 12.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    alerted.firstOrNull()?.let { (id, title, project) ->
                        ClaudeAlertBanner(
                            title = title,
                            project = project,
                            others = alerted.size - 1,
                            onOpen = { viewModel.focusSession(id) },
                            onDismiss = { viewModel.dismissAlert(id) },
                        )
                    }
                    macAlerts.firstOrNull()?.let { alert ->
                        MacAlertBanner(alert, others = macAlerts.size - 1, onDismiss = { viewModel.dismissMacAlert(alert.id) })
                    }
                }
                if (choosingAlerts) {
                    AlertSettingsDialog(alertsOff, viewModel::setAlertOn) { choosingAlerts = false }
                }

                if (resting) {
                    RestScreen(
                        waitingClaude = claudeSessions.count { it.state == "waiting" },
                        waitingGemini = geminiSessions.count { it.state == "waiting" },
                        alert = macAlerts.firstOrNull(),
                    )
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
    }
}

/** Shared Liquid Glass backdrop for MacDash tiles and chrome. */
class PanelBackdrop(val image: ImageBitmap?, val pan: () -> Float)

val LocalPanelBackdrop = compositionLocalOf { PanelBackdrop(null) { 0.5f } }

/** Tap-to-jump page strip with live status dots for Claude and Gemini. */
@Composable
private fun PageStrip(
    pages: List<PanelPage>,
    current: Int,
    statusFor: (PanelPage) -> PageDotStatus,
    onSelect: (Int) -> Unit,
    colorPickerOpen: Boolean,
    onToggleColorPicker: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val backdrop = LocalPanelBackdrop.current
    val shape = RoundedCornerShape(20.dp)
    Box(modifier.clip(shape)) {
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
        Row(
            Modifier.padding(horizontal = 6.dp, vertical = 3.dp),
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            // Long labels (French, with dots) scroll, so the color button always has its place.
            Row(
                Modifier.weight(1f, fill = false).clip(RoundedCornerShape(14.dp)).horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(2.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
            pages.forEachIndexed { index, page ->
                val selected = index == current
                val intoView = remember { BringIntoViewRequester() }
                LaunchedEffect(selected) { if (selected) intoView.bringIntoView() }
                val dotColor = when (statusFor(page)) {
                    PageDotStatus.Critical -> LimitHighColor
                    PageDotStatus.Attention -> WaitingColor
                    PageDotStatus.Working -> WorkingColor
                    PageDotStatus.None -> null
                }
                val label = stringResource(
                    when (page) {
                        PanelPage.Dashboard -> R.string.page_dashboard
                        PanelPage.Claude -> R.string.page_claude
                        PanelPage.Gemini -> R.string.page_gemini
                        PanelPage.Today -> R.string.today_title
                        PanelPage.Controls -> R.string.controls_title
                    },
                )
                Row(
                    Modifier
                        .bringIntoViewRequester(intoView)
                        .clip(RoundedCornerShape(14.dp))
                        .background(if (selected) Color.White.copy(alpha = 0.16f) else Color.Transparent)
                        .clickable { onSelect(index) }
                        .padding(horizontal = 10.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (dotColor != null) {
                        Box(Modifier.size(6.dp).clip(CircleShape).background(dotColor))
                        Spacer(Modifier.width(5.dp))
                    }
                    Text(
                        label,
                        style = MaterialTheme.typography.labelSmall,
                        color = if (selected) MaterialTheme.colorScheme.onSurface
                        else MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                    )
                }
            }
            }
            Box(
                Modifier
                    .clip(CircleShape)
                    .background(if (colorPickerOpen) Color.White.copy(alpha = 0.2f) else Color.Transparent)
                    .clickable(onClick = onToggleColorPicker)
                    .padding(6.dp),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = Icons.Filled.Palette,
                    contentDescription = stringResource(R.string.backdrop_picker),
                    tint = if (colorPickerOpen) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(16.dp),
                )
            }
        }
    }
}

/** Floating Liquid Glass swatch bar for switching MacDash's ambient backdrop color. */
@Composable
private fun BackdropColorPicker(
    selected: GlassBackdropPreset,
    onSelect: (GlassBackdropPreset) -> Unit,
    modifier: Modifier = Modifier,
) {
    val backdrop = LocalPanelBackdrop.current
    val shape = RoundedCornerShape(22.dp)
    Box(modifier.clip(shape)) {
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
        Row(
            Modifier.padding(horizontal = 10.dp, vertical = 7.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            GlassBackdropPreset.entries.forEach { preset ->
                val isSelected = preset == selected
                Box(
                    Modifier
                        .size(26.dp)
                        .clip(CircleShape)
                        .background(Color(preset.swatchArgb))
                        .then(if (isSelected) Modifier.border(2.dp, Color.White, CircleShape) else Modifier.border(1.dp, Color.White.copy(alpha = 0.35f), CircleShape))
                        .clickable { onSelect(preset) },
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
