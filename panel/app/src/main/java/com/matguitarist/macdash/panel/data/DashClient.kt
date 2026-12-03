package com.matguitarist.macdash.panel.data

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import java.util.concurrent.TimeUnit

/** Where to connect. USB mode is 127.0.0.1 through `adb reverse`, with no token. */
data class ConnectionTarget(
    val host: String,
    val port: Int,
    val token: String?,
) {
    val isUsb: Boolean get() = host == "127.0.0.1" || host == "localhost"

    val url: String
        get() {
            // IPv6 literals need brackets in a URL.
            val hostPart = if (host.contains(':')) "[$host]" else host
            return "ws://$hostPart:$port"
        }
}

sealed interface ConnectionStatus {
    data object Idle : ConnectionStatus
    data class Connecting(val target: ConnectionTarget, val attempt: Int) : ConnectionStatus
    data class Connected(val target: ConnectionTarget, val hostName: String) : ConnectionStatus
    data class Retrying(val target: ConnectionTarget, val reason: String, val inSeconds: Int) : ConnectionStatus
}

/**
 * WebSocket connection to the Mac agent. Reconnects automatically with a
 * capped backoff until [disconnect] is called, so unplugging the cable or a
 * Mac reboot doesn't need a tap on the phone.
 */
class DashClient(private val scope: CoroutineScope) {

    private val httpClient = OkHttpClient.Builder()
        .connectTimeout(5, TimeUnit.SECONDS)
        .readTimeout(0, TimeUnit.MILLISECONDS) // stream stays open
        .pingInterval(15, TimeUnit.SECONDS)    // detects dead Wi-Fi links
        .build()

    private val _status = MutableStateFlow<ConnectionStatus>(ConnectionStatus.Idle)
    val status: StateFlow<ConnectionStatus> = _status.asStateFlow()

    private val _hello = MutableStateFlow<HelloMessage?>(null)
    val hello: StateFlow<HelloMessage?> = _hello.asStateFlow()

    private val _stats = MutableStateFlow<StatsMessage?>(null)
    val stats: StateFlow<StatsMessage?> = _stats.asStateFlow()

    private val _actionResults = MutableSharedFlow<ActionResultMessage>(extraBufferCapacity = 16)
    val actionResults: SharedFlow<ActionResultMessage> = _actionResults.asSharedFlow()

    private val _agentErrors = MutableSharedFlow<String>(extraBufferCapacity = 8)
    val agentErrors: SharedFlow<String> = _agentErrors.asSharedFlow()

    @Volatile private var socket: WebSocket? = null
    @Volatile private var target: ConnectionTarget? = null
    private var retryJob: Job? = null
    private var attempt = 0

    fun connect(newTarget: ConnectionTarget) {
        disconnect()
        target = newTarget
        attempt = 0
        open()
    }

    fun disconnect() {
        target = null
        retryJob?.cancel()
        retryJob = null
        socket?.close(1000, "bye")
        socket = null
        _hello.value = null
        _stats.value = null
        _status.value = ConnectionStatus.Idle
    }

    /** Returns false if not connected (the tap is dropped rather than queued). */
    fun runAction(actionId: String): Boolean =
        socket?.takeIf { _status.value is ConnectionStatus.Connected }
            ?.send(MessageCodec.runAction(actionId)) ?: false

    /** Sends a message made by [MessageCodec]; false if not connected. */
    fun send(text: String): Boolean =
        socket?.takeIf { _status.value is ConnectionStatus.Connected }?.send(text) ?: false

    /**
     * Sends the buttons' new order and shows it at once; the Mac answers with a
     * hello in that order, or with its own order if it refused. False if not connected.
     */
    fun reorderActions(ids: List<String>): Boolean {
        val current = _hello.value ?: return false
        val sent = socket?.takeIf { _status.value is ConnectionStatus.Connected }
            ?.send(MessageCodec.reorderActions(ids)) ?: false
        if (sent) {
            val byId = current.actions.associateBy { it.id }
            _hello.value = current.copy(actions = ids.mapNotNull { byId[it] })
        }
        return sent
    }

    private fun open() {
        val currentTarget = target ?: return
        attempt += 1
        _status.value = ConnectionStatus.Connecting(currentTarget, attempt)
        val request = Request.Builder().url(currentTarget.url).build()
        socket = httpClient.newWebSocket(request, Listener(currentTarget))
    }

    private fun scheduleRetry(failedTarget: ConnectionTarget, reason: String) {
        if (target != failedTarget) return // user disconnected or switched Mac meanwhile
        val delaySeconds = minOf(2 * attempt, 10)
        _status.value = ConnectionStatus.Retrying(failedTarget, reason, delaySeconds)
        retryJob?.cancel()
        retryJob = scope.launch {
            delay(delaySeconds * 1000L)
            if (target == failedTarget) open()
        }
    }

    private inner class Listener(private val listenerTarget: ConnectionTarget) : WebSocketListener() {

        /** Ignore callbacks from a socket we already replaced. */
        private fun isCurrent(webSocket: WebSocket) = webSocket === socket

        override fun onOpen(webSocket: WebSocket, response: Response) {
            if (!isCurrent(webSocket)) return
            // Wi-Fi connections must authenticate first; USB is trusted by the agent.
            listenerTarget.token?.takeIf { it.isNotBlank() && !listenerTarget.isUsb }?.let {
                webSocket.send(MessageCodec.auth(it.trim().uppercase()))
            }
        }

        override fun onMessage(webSocket: WebSocket, text: String) {
            if (!isCurrent(webSocket)) return
            when (val message = MessageCodec.decode(text)) {
                is AgentMessage.Hello -> {
                    attempt = 0
                    _hello.value = message.value
                    _status.value = ConnectionStatus.Connected(listenerTarget, message.value.hostName)
                }
                is AgentMessage.Stats -> _stats.value = message.value
                is AgentMessage.ActionResult -> _actionResults.tryEmit(message.value)
                is AgentMessage.Error -> _agentErrors.tryEmit(message.value.message)
                null -> Unit
            }
        }

        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
            webSocket.close(1000, null)
        }

        override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
            if (!isCurrent(webSocket)) return
            // A blank reason reads "Connection closed" in the phone's language.
            scheduleRetry(listenerTarget, reason)
        }

        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
            if (!isCurrent(webSocket)) return
            scheduleRetry(listenerTarget, t.message ?: t.javaClass.simpleName)
        }
    }
}
