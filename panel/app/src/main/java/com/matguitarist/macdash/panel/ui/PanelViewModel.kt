package com.matguitarist.macdash.panel.ui

import android.app.Application
import android.os.Build
import android.provider.Settings
import android.content.Context
import android.media.RingtoneManager
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.matguitarist.macdash.panel.R
import com.matguitarist.macdash.panel.data.ConnectionSettings
import com.matguitarist.macdash.panel.data.ConnectionStatus
import com.matguitarist.macdash.panel.data.MacAlert
import com.matguitarist.macdash.panel.data.MessageCodec
import com.matguitarist.macdash.panel.data.ProcessUsage
import com.matguitarist.macdash.panel.data.TaskItem
import kotlinx.coroutines.Job
import com.matguitarist.macdash.panel.data.ConnectionTarget
import com.matguitarist.macdash.panel.data.DashClient
import com.matguitarist.macdash.panel.data.MacDiscovery
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** Rolling history for the sparklines (one point per stats message ≈ 1 s). */
data class StatsHistory(
    val cpu: List<Float> = emptyList(),
    val gpu: List<Float> = emptyList(),
    val memory: List<Float> = emptyList(),
    val download: List<Float> = emptyList(),
    val upload: List<Float> = emptyList(),
    val power: List<Float> = emptyList(),
) {
    fun append(cpu: Float, gpu: Float, memory: Float, download: Float, upload: Float, power: Float) = StatsHistory(
        cpu = this.cpu.appendCapped(cpu),
        gpu = this.gpu.appendCapped(gpu),
        memory = this.memory.appendCapped(memory),
        download = this.download.appendCapped(download),
        upload = this.upload.appendCapped(upload),
        power = this.power.appendCapped(power),
    )

    private fun List<Float>.appendCapped(value: Float) = (this + value).takeLast(MAX_POINTS)

    companion object {
        const val MAX_POINTS = 60
    }
}

class PanelViewModel(application: Application) : AndroidViewModel(application) {

    private val settings = ConnectionSettings(application)
    val discovery = MacDiscovery(application)
    val client = DashClient(viewModelScope, panelName = phoneName(application))

    private val _history = MutableStateFlow(StatsHistory())
    val history: StateFlow<StatsHistory> = _history.asStateFlow()

    /** Action IDs that just succeeded (true) or failed (false), cleared after a moment. */
    private val _actionFeedback = MutableStateFlow<Map<String, Boolean>>(emptyMap())
    val actionFeedback: StateFlow<Map<String, Boolean>> = _actionFeedback.asStateFlow()

    /** Short messages for the snackbar (failed actions, agent errors). */
    private val _messages = MutableSharedFlow<String>(extraBufferCapacity = 8)
    val messages: SharedFlow<String> = _messages.asSharedFlow()

    /** Read once: its pairing code comes out of the Keystore. */
    var savedTarget: ConnectionTarget? = settings.load()
        private set

    private val prefs = application.getSharedPreferences("panel", Context.MODE_PRIVATE)

    // Session alerts (Claude & Gemini) --------------------------------------

    /** Each session's state in the last stats; null until the first ones after connecting. */
    private var lastClaudeStates: Map<String, String>? = null
    private var lastGeminiStates: Map<String, String>? = null

    /** Sessions that handed the turn back and haven't been looked at, newest first. */
    private val _claudeAlerts = MutableStateFlow<List<String>>(emptyList())
    val claudeAlerts: StateFlow<List<String>> = _claudeAlerts.asStateFlow()

    private val _geminiAlerts = MutableStateFlow<List<String>>(emptyList())
    val geminiAlerts: StateFlow<List<String>> = _geminiAlerts.asStateFlow()

    private val _chimeOn = MutableStateFlow(prefs.getBoolean(KEY_CHIME, true))
    val chimeOn: StateFlow<Boolean> = _chimeOn.asStateFlow()

    // Mac alerts --------------------------------------------------------------

    private var lastAlertIds: Set<String>? = null
    private var dismissedAlerts: Set<String> = emptySet()
    private val _macAlerts = MutableStateFlow<List<MacAlert>>(emptyList())
    val macAlerts: StateFlow<List<MacAlert>> = _macAlerts.asStateFlow()

    private val _alertsOff = MutableStateFlow(
        AlertKind.entries.filterNot { prefs.getBoolean(KEY_ALERT + it.wire, true) }.toSet(),
    )
    val alertsOff: StateFlow<Set<AlertKind>> = _alertsOff.asStateFlow()

    // Details of one tile ----------------------------------------------------

    private val _openDetail = MutableStateFlow<DetailMetric?>(null)
    val openDetail: StateFlow<DetailMetric?> = _openDetail.asStateFlow()
    private var detailJob: Job? = null
    private var pauseJob: Job? = null

    // Today page ------------------------------------------------------------

    /** Completed on the phone and waiting for the Mac to agree: hidden at once. */
    private val _doneTasks = MutableStateFlow<Set<String>>(emptySet())
    val doneTasks: StateFlow<Set<String>> = _doneTasks.asStateFlow()
    private val reopening = mutableSetOf<String>()
    private val taskTitles = mutableMapOf<String, String>()

    /** A task the Mac completed: the snackbar offers Undo. */
    private val _completed = MutableSharedFlow<TaskItem>(extraBufferCapacity = 4)
    val completed: SharedFlow<TaskItem> = _completed.asSharedFlow()

    // Screen care -----------------------------------------------------------

    private val _resting = MutableStateFlow(false)
    val resting: StateFlow<Boolean> = _resting.asStateFlow()
    private var lastTouch = System.currentTimeMillis()
    private var offlineSince: Long? = null

    // Controls --------------------------------------------------------------

    private var pendingVolume: Double? = null
    private var volumeJob: Job? = null

    init {
        viewModelScope.launch {
            client.stats.collect { stats ->
                if (stats == null) {
                    _history.value = StatsHistory()
                    lastClaudeStates = null
                    lastGeminiStates = null
                    _claudeAlerts.value = emptyList()
                    _geminiAlerts.value = emptyList()
                    lastAlertIds = null
                    dismissedAlerts = emptySet()
                    _macAlerts.value = emptyList()
                    return@collect
                }
                var shouldChime = false
                stats.claude?.let { claude ->
                    val fresh = PanelRules.newlyWaiting(lastClaudeStates, claude.sessions)
                    val waiting = claude.sessions.filter { it.state == "waiting" }.map { it.id }.toSet()
                    // An alert ends when its session works again or leaves the list.
                    _claudeAlerts.update { alerts -> (fresh.map { it.id } + alerts).distinct().filter { it in waiting } }
                    if (fresh.isNotEmpty()) shouldChime = true
                    lastClaudeStates = claude.sessions.associate { it.id to it.state }
                }
                stats.gemini?.let { gemini ->
                    val fresh = PanelRules.newlyWaitingSessions(lastGeminiStates, gemini.sessions, { it.id }, { it.state })
                    val waiting = gemini.sessions.filter { it.state == "waiting" }.map { it.id }.toSet()
                    _geminiAlerts.update { alerts -> (fresh.map { it.id } + alerts).distinct().filter { it in waiting } }
                    if (fresh.isNotEmpty()) shouldChime = true
                    lastGeminiStates = gemini.sessions.associate { it.id to it.state }
                }
                val ids = stats.alerts.map { it.id }.toSet()
                // A dismissed alert may come back once it has ended.
                dismissedAlerts = dismissedAlerts intersect ids
                val fresh = PanelRules.newAlerts(lastAlertIds, stats.alerts)
                if (PanelRules.visibleAlerts(fresh, _alertsOff.value, dismissedAlerts).isNotEmpty()) shouldChime = true
                lastAlertIds = ids
                _macAlerts.value = PanelRules.visibleAlerts(stats.alerts, _alertsOff.value, dismissedAlerts)
                if (shouldChime && _chimeOn.value) chime()
                val memoryPercent = if (stats.memory.totalBytes > 0) {
                    stats.memory.usedBytes * 100f / stats.memory.totalBytes
                } else 0f
                _history.update {
                    it.append(
                        cpu = stats.cpu.total.toFloat(),
                        gpu = (stats.gpu?.utilization ?: 0.0).toFloat(),
                        memory = memoryPercent,
                        download = stats.network.receivedBytesPerSecond.toFloat(),
                        upload = stats.network.sentBytesPerSecond.toFloat(),
                        power = (stats.power?.systemWatts ?: 0.0).toFloat(),
                    )
                }
            }
        }
        viewModelScope.launch {
            client.actionResults.collect { result ->
                if (result.id.startsWith("task:")) taskResult(result.id.removePrefix("task:"), result.ok)
                showFeedback(result.id, result.ok)
                if (!result.ok) _messages.tryEmit(result.message?.let(::agentText) ?: getApplication<Application>().getString(R.string.action_failed))
            }
        }
        viewModelScope.launch {
            client.agentErrors.collect { _messages.tryEmit(agentText(it)) }
        }

        // Rest the screen when nobody is at the Mac, checked once a second.
        viewModelScope.launch {
            while (true) {
                val now = System.currentTimeMillis()
                val connected = client.status.value is ConnectionStatus.Connected
                offlineSince = if (connected) null else offlineSince ?: now
                // Only a panel that has shown a Mac rests; the connect screen stays lit.
                _resting.value = client.hello.value != null && PanelRules.shouldRest(
                    presence = client.stats.value?.presence,
                    connected = connected,
                    offlineSinceMs = offlineSince,
                    lastTouchMs = lastTouch,
                    now = now,
                )
                delay(1_000)
            }
        }

        // Reconnect to the last Mac automatically (panel use = no taps after reboot).
        savedTarget?.let { client.connect(it) }
    }

    /** The name people gave the phone, else its model. */
    private fun phoneName(application: Application): String =
        Settings.Global.getString(application.contentResolver, "device_name")?.takeIf { it.isNotBlank() } ?: Build.MODEL

    /** The panel is in front again. */
    fun onShown() {
        pauseJob?.cancel()
        lastTouch = System.currentTimeMillis()
        offlineSince = null
        client.resume()
    }

    /**
     * Another app is in front or the screen is off: a few seconds later the Mac can stop working for
     * a panel nobody sees. Android freezes a hidden app soon after anyway, connection and all.
     */
    fun onHidden() {
        pauseJob?.cancel()
        pauseJob = viewModelScope.launch {
            delay(HIDDEN_GRACE_MS)
            client.pause()
        }
    }

    fun connect(target: ConnectionTarget) {
        settings.save(target)
        savedTarget = target
        client.connect(target)
    }

    fun disconnect() {
        settings.clear()
        savedTarget = null
        closeDetails()
        client.disconnect()
    }

    // Mac alerts ----------------------------------------------------------------

    fun dismissMacAlert(id: String) {
        dismissedAlerts = dismissedAlerts + id
        _macAlerts.update { alerts -> alerts.filterNot { it.id == id } }
    }

    fun setAlertOn(kind: AlertKind, on: Boolean) {
        _alertsOff.update { if (on) it - kind else it + kind }
        prefs.edit().putBoolean(KEY_ALERT + kind.wire, on).apply()
        client.stats.value?.let {
            _macAlerts.value = PanelRules.visibleAlerts(it.alerts, _alertsOff.value, dismissedAlerts)
        }
    }

    // Details -------------------------------------------------------------------

    /** Asks for the metric now and every 3 s while its details are open. */
    fun openDetails(metric: DetailMetric) {
        closeDetails()
        _openDetail.value = metric
        detailJob = viewModelScope.launch {
            while (true) {
                if (!_resting.value) client.send(MessageCodec.details(metric.wire))
                delay(3_000)
            }
        }
    }

    fun closeDetails() {
        detailJob?.cancel()
        _openDetail.value = null
        client.clearDetails()
    }

    fun quitProcess(process: ProcessUsage) = sendOrComplain(MessageCodec.quitProcess(process.id))

    fun runAction(actionId: String) {
        if (!client.runAction(actionId)) {
            showFeedback(actionId, ok = false)
            _messages.tryEmit(getApplication<Application>().getString(R.string.not_connected))
        }
    }

    fun moveActions(ids: List<String>) {
        if (!client.reorderActions(ids)) {
            _messages.tryEmit(getApplication<Application>().getString(R.string.not_connected))
        }
    }

    /** Any touch on the phone; true when it woke a resting screen (so the tap does nothing else). */
    fun onTouch(): Boolean {
        lastTouch = System.currentTimeMillis()
        val wasResting = _resting.value
        _resting.value = false
        return wasResting
    }

    // Claude ------------------------------------------------------------------

    fun focusSession(sessionId: String) {
        dismissAlert(sessionId)
        sendOrComplain(MessageCodec.focusSession(sessionId))
    }

    fun dismissAlert(sessionId: String) {
        _claudeAlerts.update { it - sessionId }
        _geminiAlerts.update { it - sessionId }
    }

    fun setChime(on: Boolean) {
        _chimeOn.value = on
        prefs.edit().putBoolean(KEY_CHIME, on).apply()
        if (on) chime()
    }

    /** The phone's notification sound, at the phone's notification volume. */
    private fun chime() {
        val app = getApplication<Application>()
        runCatching {
            RingtoneManager.getRingtone(app, RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION))?.play()
        }
    }

    // Today ---------------------------------------------------------------------

    fun completeTask(task: TaskItem) {
        taskTitles[task.id] = task.title
        _doneTasks.update { it + task.id }
        if (!client.send(MessageCodec.completeTask(task.id))) {
            _doneTasks.update { it - task.id }
            _messages.tryEmit(getApplication<Application>().getString(R.string.not_connected))
        }
    }

    fun reopenTask(task: TaskItem) {
        reopening += task.id
        sendOrComplain(MessageCodec.reopenTask(task.id))
    }

    private fun taskResult(taskId: String, ok: Boolean) {
        val wasReopen = reopening.remove(taskId)
        when {
            // Back in the list once the Mac has read it again.
            wasReopen && ok -> _doneTasks.update { it - taskId }
            wasReopen -> Unit
            ok -> _completed.tryEmit(TaskItem(taskId, taskTitles[taskId].orEmpty()))
            else -> _doneTasks.update { it - taskId }
        }
    }

    // Controls ------------------------------------------------------------------

    fun setOutput(deviceId: String) = sendOrComplain(MessageCodec.control("output", device = deviceId))
    fun setMuted(on: Boolean) = sendOrComplain(MessageCodec.control("mute", on = on))
    fun setMicrophoneMuted(on: Boolean) = sendOrComplain(MessageCodec.control("microphone", on = on))
    fun setKeepAwake(on: Boolean) = sendOrComplain(MessageCodec.control("keepAwake", on = on))
    fun lockScreen() = sendOrComplain(MessageCodec.control("lockScreen"))
    fun sleepDisplays() = sendOrComplain(MessageCodec.control("sleepDisplays"))
    fun mediaPlayPause() = sendOrComplain(MessageCodec.control("mediaPlayPause"))
    fun mediaNext() = sendOrComplain(MessageCodec.control("mediaNext"))
    fun mediaPrevious() = sendOrComplain(MessageCodec.control("mediaPrevious"))

    /** The slider sends at most every 80 ms while it moves, and always its last value. */
    fun setVolume(level: Double) {
        pendingVolume = level
        if (volumeJob?.isActive == true) return
        volumeJob = viewModelScope.launch {
            while (true) {
                val next = pendingVolume ?: break
                pendingVolume = null
                client.send(MessageCodec.control("volume", level = next))
                delay(80)
            }
        }
    }

    private fun sendOrComplain(text: String) {
        if (!client.send(text)) _messages.tryEmit(getApplication<Application>().getString(R.string.not_connected))
    }

    private fun showFeedback(actionId: String, ok: Boolean) {
        _actionFeedback.update { it + (actionId to ok) }
        viewModelScope.launch {
            delay(1_200)
            _actionFeedback.update { it - actionId }
        }
    }

    companion object {
        private const val KEY_CHIME = "claudeChime"
        private const val KEY_ALERT = "alert_"
        private const val HIDDEN_GRACE_MS = 5_000L
    }

    override fun onCleared() {
        discovery.stop()
        client.disconnect()
    }

    /** The agent writes its messages in English; the ones the panel knows read in the phone's language. */
    fun agentText(message: String): String {
        val id = when (message) {
            "Pairing token required" -> R.string.agent_token_required
            "Wrong pairing token" -> R.string.agent_wrong_token
            "Malformed message" -> R.string.agent_malformed
            "Unknown action" -> R.string.agent_unknown_action
            "Accessibility permission needed" -> R.string.agent_accessibility
            "Couldn't move the button" -> R.string.agent_move_failed
            // An agent before 0.4.0 can't save a new order.
            "Unknown message type: reorderActions" -> R.string.agent_update_to_move
            "No terminal tab shows this session" -> R.string.agent_no_tab
            "That session is gone" -> R.string.agent_session_gone
            "That task is gone" -> R.string.agent_task_gone
            // Agents before 0.8.0 still say Thimble, Slipway's first name.
            "Slipway isn't installed", "Thimble isn't installed" -> R.string.agent_no_slipway
            "Slipway didn't answer", "Thimble didn't answer" -> R.string.agent_slipway_silent
            "Slipway isn't open" -> R.string.agent_slipway_closed
            "That process is gone" -> R.string.agent_process_gone
            "This process can't be quit from here", "Couldn't quit it" -> R.string.agent_quit_failed
            "That sound output is gone" -> R.string.agent_output_gone
            "Couldn't change the sound output" -> R.string.agent_output_failed
            "This output sets its own volume" -> R.string.agent_fixed_volume
            "Couldn't change the volume" -> R.string.agent_volume_failed
            "This output can't be muted", "Couldn't mute" -> R.string.agent_mute_failed
            "No microphone" -> R.string.agent_no_microphone
            "This microphone can't be muted" -> R.string.agent_microphone_failed
            "Couldn't keep the Mac awake" -> R.string.agent_awake_failed
            // Pages an older agent doesn't know yet.
            else -> if (message.startsWith("Unknown message type:")) R.string.agent_update_needed else return message
        }
        return getApplication<Application>().getString(id)
    }
}
