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
import java.net.URI
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLContext
import javax.net.ssl.X509TrustManager

/** Where to connect. USB mode is 127.0.0.1 through `adb reverse`, with no token. */
data class ConnectionTarget(
    val host: String,
    val port: Int,
    val token: String?,
    /** 64-char hex SHA-256 fingerprint of the Mac's self-signed TLS certificate; null = cleartext ws://. */
    val certFingerprint: String? = null,
) {
    val isUsb: Boolean get() = host == "127.0.0.1" || host == "localhost"
    val isTls: Boolean get() = !isUsb && !certFingerprint.isNullOrBlank()

    val url: String
        get() {
            // IPv6 literals need brackets in a URL.
            val hostPart = if (host.contains(':')) "[$host]" else host
            val scheme = if (isTls) "wss" else "ws"
            return "$scheme://$hostPart:$port"
        }
}

/** Parses `macdash://pair?host=...&port=8766&token=...&fp=...` scanned from the Mac's menu bar QR code. */
object PairingUri {
    fun parse(raw: String): ConnectionTarget? {
        val uri = runCatching { URI(raw.trim()) }.getOrNull() ?: return null
        if (uri.scheme != "macdash" || uri.host != "pair") return null
        val params = (uri.rawQuery ?: return null)
            .split('&')
            .mapNotNull { part ->
                val eq = part.indexOf('=')
                if (eq <= 0) null
                else java.net.URLDecoder.decode(part.substring(0, eq), "UTF-8") to
                    java.net.URLDecoder.decode(part.substring(eq + 1), "UTF-8")
            }
            .toMap()
        val host = params["host"]?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        val port = params["port"]?.toIntOrNull()?.takeIf { it in 1..65535 } ?: return null
        val token = params["token"]?.trim()?.uppercase()?.takeIf { it.isNotEmpty() } ?: return null
        val fp = params["fp"]?.trim()?.lowercase()?.takeIf { it.length == 64 && it.all { c -> c in '0'..'9' || c in 'a'..'f' } }
            ?: return null
        return ConnectionTarget(host = host, port = port, token = token, certFingerprint = fp)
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
class DashClient(private val scope: CoroutineScope, private val panelName: String? = null) {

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

    private val _details = MutableStateFlow<DetailsMessage?>(null)
    val details: StateFlow<DetailsMessage?> = _details.asStateFlow()

    @Volatile private var socket: WebSocket? = null
    /** The attempt whose callbacks count. Set before its socket exists: a refused connection can answer first. */
    @Volatile private var current: Listener? = null
    @Volatile private var target: ConnectionTarget? = null
    @Volatile private var paused = false
    private var retryJob: Job? = null
    @Volatile private var attempt = 0

    fun connect(newTarget: ConnectionTarget) {
        disconnect()
        target = newTarget
        attempt = 0
        if (!paused) open()
    }

    /** Lets go of the Mac while nobody sees the panel, keeping what it shows. [resume] connects again. */
    fun pause() {
        if (paused) return
        paused = true
        closeSocket()
    }

    fun resume() {
        if (!paused) return
        paused = false
        attempt = 0
        if (target != null) open()
    }

    private fun closeSocket() {
        retryJob?.cancel()
        retryJob = null
        current = null
        socket?.close(1000, "bye")
        socket = null
    }

    fun clearDetails() {
        _details.value = null
    }

    fun disconnect() {
        target = null
        closeSocket()
        _details.value = null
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

    private fun clientFor(target: ConnectionTarget): OkHttpClient {
        val expectedHex = target.certFingerprint?.takeIf { target.isTls }?.lowercase() ?: return httpClient
        val trustManager = object : X509TrustManager {
            override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) = Unit
            override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
            override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {
                val leaf = chain?.firstOrNull() ?: throw CertificateException("Missing server certificate")
                val digest = MessageDigest.getInstance("SHA-256").digest(leaf.encoded)
                val actualHex = digest.joinToString("") { "%02x".format(it) }
                if (actualHex != expectedHex) {
                    throw CertificateException("Certificate fingerprint mismatch")
                }
            }
        }
        val sslContext = SSLContext.getInstance("TLS").apply {
            init(null, arrayOf(trustManager), SecureRandom())
        }
        return httpClient.newBuilder()
            .sslSocketFactory(sslContext.socketFactory, trustManager)
            // Self-signed LAN cert is authenticated directly by its pinned SHA-256 digest.
            .hostnameVerifier { _, _ -> true }
            .build()
    }

    private fun open() {
        val currentTarget = target ?: return
        attempt += 1
        _status.value = ConnectionStatus.Connecting(currentTarget, attempt)
        val request = Request.Builder().url(currentTarget.url).build()
        val listener = Listener(currentTarget)
        current = listener
        socket = clientFor(currentTarget).newWebSocket(request, listener)
    }

    private fun scheduleRetry(failedTarget: ConnectionTarget, reason: String) {
        if (target != failedTarget || paused) return // disconnected, switched Mac or left the panel meanwhile
        val delaySeconds = minOf(2 * attempt, 10)
        _status.value = ConnectionStatus.Retrying(failedTarget, reason, delaySeconds)
        retryJob?.cancel()
        retryJob = scope.launch {
            delay(delaySeconds * 1000L)
            if (target == failedTarget && !paused) open()
        }
    }

    private inner class Listener(private val listenerTarget: ConnectionTarget) : WebSocketListener() {

        /** Ignore callbacks from a socket we already replaced. */
        private val isCurrent get() = this === current

        override fun onOpen(webSocket: WebSocket, response: Response) {
            if (!isCurrent) return
            // Wi-Fi connections must authenticate first; USB is trusted by the agent.
            listenerTarget.token?.takeIf { it.isNotBlank() && !listenerTarget.isUsb }?.let {
                webSocket.send(MessageCodec.auth(it.trim().uppercase()))
            }
        }

        override fun onMessage(webSocket: WebSocket, text: String) {
            if (!isCurrent) return
            when (val message = MessageCodec.decode(text)) {
                is AgentMessage.Hello -> {
                    attempt = 0
                    if (_status.value !is ConnectionStatus.Connected && message.value.isAtLeast(0, 8)) {
                        panelName?.let { webSocket.send(MessageCodec.panel(it)) }
                    }
                    _hello.value = message.value
                    _status.value = ConnectionStatus.Connected(listenerTarget, message.value.hostName)
                }
                is AgentMessage.Stats -> _stats.value = message.value
                is AgentMessage.ActionResult -> _actionResults.tryEmit(message.value)
                is AgentMessage.Details -> _details.value = message.value
                is AgentMessage.Error -> _agentErrors.tryEmit(message.value.message)
                null -> Unit
            }
        }

        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
            webSocket.close(1000, null)
        }

        override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
            if (!isCurrent) return
            // A blank reason reads "Connection closed" in the phone's language.
            scheduleRetry(listenerTarget, reason)
        }

        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
            if (!isCurrent) return
            scheduleRetry(listenerTarget, t.message ?: t.javaClass.simpleName)
        }
    }
}
