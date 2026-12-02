package com.matguitarist.macdash.panel.ui

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.matguitarist.macdash.panel.R
import com.matguitarist.macdash.panel.data.ConnectionSettings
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
    val client = DashClient(viewModelScope)

    private val _history = MutableStateFlow(StatsHistory())
    val history: StateFlow<StatsHistory> = _history.asStateFlow()

    /** Action IDs that just succeeded (true) or failed (false), cleared after a moment. */
    private val _actionFeedback = MutableStateFlow<Map<String, Boolean>>(emptyMap())
    val actionFeedback: StateFlow<Map<String, Boolean>> = _actionFeedback.asStateFlow()

    /** Short messages for the snackbar (failed actions, agent errors). */
    private val _messages = MutableSharedFlow<String>(extraBufferCapacity = 8)
    val messages: SharedFlow<String> = _messages.asSharedFlow()

    val savedTarget: ConnectionTarget? get() = settings.load()

    init {
        viewModelScope.launch {
            client.stats.collect { stats ->
                if (stats == null) {
                    _history.value = StatsHistory()
                    return@collect
                }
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
                showFeedback(result.id, result.ok)
                if (!result.ok) _messages.tryEmit(result.message?.let(::agentText) ?: getApplication<Application>().getString(R.string.action_failed))
            }
        }
        viewModelScope.launch {
            client.agentErrors.collect { _messages.tryEmit(agentText(it)) }
        }

        // Reconnect to the last Mac automatically (panel use = no taps after reboot).
        settings.load()?.let { client.connect(it) }
    }

    fun connect(target: ConnectionTarget) {
        settings.save(target)
        client.connect(target)
    }

    fun disconnect() {
        settings.clear()
        client.disconnect()
    }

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

    private fun showFeedback(actionId: String, ok: Boolean) {
        _actionFeedback.update { it + (actionId to ok) }
        viewModelScope.launch {
            delay(1_200)
            _actionFeedback.update { it - actionId }
        }
    }

    override fun onCleared() {
        discovery.stop()
        client.disconnect()
    }

    /** The agent writes its messages in English; the ones the panel knows read in the phone's language. */
    private fun agentText(message: String): String {
        val id = when (message) {
            "Pairing token required" -> R.string.agent_token_required
            "Wrong pairing token" -> R.string.agent_wrong_token
            "Malformed message" -> R.string.agent_malformed
            "Unknown action" -> R.string.agent_unknown_action
            "Accessibility permission needed" -> R.string.agent_accessibility
            "Couldn't move the button" -> R.string.agent_move_failed
            // An agent before 0.4.0 can't save a new order.
            "Unknown message type: reorderActions" -> R.string.agent_update_to_move
            else -> return message
        }
        return getApplication<Application>().getString(id)
    }
}
