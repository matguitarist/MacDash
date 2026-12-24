package com.matguitarist.macdash.panel.data

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

// Wire format shared with the Mac agent (agent/Sources/MacDashAgent/Protocol/Messages.swift).
// See PROTOCOL.md. Unknown fields are ignored so the agent can add data safely.

@Serializable
data class ActionInfo(val id: String, val title: String, val icon: String)

@Serializable
data class HelloMessage(
    val protocolVersion: Int,
    val hostName: String,
    val agentVersion: String,
    val actions: List<ActionInfo>,
) {
    /** True when the agent is [major].[minor] or newer. */
    fun isAtLeast(major: Int, minor: Int): Boolean {
        val parts = agentVersion.split('.').map { it.toIntOrNull() ?: 0 }
        val agentMajor = parts.getOrElse(0) { 0 }
        return agentMajor > major || (agentMajor == major && parts.getOrElse(1) { 0 } >= minor)
    }
}

@Serializable
data class CpuStats(val total: Double, val cores: List<Double>)

@Serializable
data class MemoryStats(
    val usedBytes: Long,
    val totalBytes: Long,
    val compressedBytes: Long,
    val swapUsedBytes: Long,
)

@Serializable
data class GpuStats(val utilization: Double)

@Serializable
data class NetworkStats(
    val receivedBytesPerSecond: Long,
    val sentBytesPerSecond: Long,
    val localAddress: String? = null,
)

@Serializable
data class DiskStats(val name: String, val usedBytes: Long, val totalBytes: Long)

/** Added in agent 0.7.0. Missing when Time Machine isn't set up. */
@Serializable
data class TimeMachineStats(
    /** Unix time in seconds of the newest successful backup. */
    val lastBackup: Double? = null,
    val running: Boolean = false,
    /** 0..1; null while unknown. */
    val progress: Double? = null,
    /** The last attempt failed. */
    val failed: Boolean = false,
    val destination: String? = null,
)

/** Added in agent 0.2.0; every field may be missing. */
@Serializable
data class ThermalStats(
    val socCelsius: Double? = null,
    val ssdCelsius: Double? = null,
    /** "nominal", "fair", "serious" or "critical" (macOS thermal pressure). */
    val state: String = "nominal",
)

/** Added in agent 0.2.0; every field may be missing. */
@Serializable
data class PowerStats(val systemWatts: Double? = null, val gpuWatts: Double? = null)

/** Added in agent 0.3.0: what Music or Spotify is playing. */
@Serializable
data class NowPlayingStats(
    val app: String,
    val title: String,
    val artist: String? = null,
    val album: String? = null,
    val isPlaying: Boolean = false,
    val durationSeconds: Double? = null,
    val positionSeconds: Double? = null,
    val artworkURL: String? = null,
)

/** Added in agent 0.3.0: Claude Code sessions and today's tokens. */
@Serializable
data class ClaudeStats(
    val sessions: List<ClaudeSession> = emptyList(),
    val today: List<ClaudeModelUsage> = emptyList(),
    /** The plan's 5-hour and weekly limits; null when Claude Code hasn't reported them. */
    val limits: ClaudeLimits? = null,
)

@Serializable
data class ClaudeLimits(
    val fiveHour: ClaudeLimitWindow? = null,
    val week: ClaudeLimitWindow? = null,
    /** When Claude Code last reported them. Unix time in milliseconds. */
    val readAt: Long = 0,
)

@Serializable
data class ClaudeLimitWindow(
    /** 0–100. */
    val usedPercent: Double = 0.0,
    /** Unix time in milliseconds. */
    val resetsAt: Long = 0,
) {
    /** Once the reset time passes, nothing is used until Claude Code says otherwise. */
    fun usedAt(now: Long): Double = if (now >= resetsAt) 0.0 else usedPercent

    /** How much of a window [lengthMs] long has gone by, 0–1. */
    fun elapsedAt(now: Long, lengthMs: Long): Double =
        (1.0 - (resetsAt - now).toDouble() / lengthMs).coerceIn(0.0, 1.0)

    /**
     * Used faster than the clock: at this rate the limit runs out before the reset.
     * Not judged in the window's first tenth, where a single reply swings it.
     */
    fun aheadOfPace(now: Long, lengthMs: Long): Boolean {
        val elapsed = elapsedAt(now, lengthMs)
        return elapsed >= 0.1 && usedAt(now) > elapsed * 100
    }

    companion object {
        const val FIVE_HOURS_MS = 5 * 3_600_000L
        const val WEEK_MS = 7 * 86_400_000L
    }
}

@Serializable
data class ClaudeSession(
    val id: String,
    val title: String,
    val project: String,
    /** "working" (Claude's turn) or "waiting" (your turn). */
    val state: String,
    /** Unix time in milliseconds. */
    val lastActivity: Long,
    val model: String? = null,
)

@Serializable
data class ClaudeModelUsage(
    val model: String,
    val inputTokens: Long = 0,
    val outputTokens: Long = 0,
    val cacheReadTokens: Long = 0,
    val cacheWriteTokens: Long = 0,
)

/** Added in agent 0.6.0: Gemini / Antigravity sessions and today's tokens. */
@Serializable
data class GeminiStats(
    val sessions: List<GeminiSession> = emptyList(),
    val today: List<GeminiModelUsage> = emptyList(),
    /** Account quota groups from `agy usage --json`; null when unavailable. */
    val limits: GeminiLimits? = null,
)

@Serializable
data class GeminiLimits(
    val groups: List<GeminiLimitGroup> = emptyList(),
    /** When `agy usage --json` last reported them. Unix time in milliseconds. */
    val readAt: Long = 0,
)

@Serializable
data class GeminiLimitGroup(
    val name: String,
    val fiveHour: ClaudeLimitWindow? = null,
    val week: ClaudeLimitWindow? = null,
)

@Serializable
data class GeminiSession(
    val id: String,
    val title: String,
    val project: String,
    /** "working" (agent's turn) or "waiting" (your turn). */
    val state: String,
    /** Unix time in milliseconds. */
    val lastActivity: Long,
    val model: String? = null,
)

@Serializable
data class GeminiModelUsage(
    val model: String,
    val inputTokens: Long = 0,
    val outputTokens: Long = 0,
    val cacheReadTokens: Long = 0,
)

/** Added in agent 0.5.0: the owner's lists in Slipway (called Thimble before agent 0.8.0). */
@Serializable
data class TasksStats(
    /** The tasks on Now. */
    val today: List<TaskItem> = emptyList(),
    val inbox: List<TaskItem> = emptyList(),
    /** Tasks waiting for the owner's review; null from agents before 0.8.0. */
    val review: List<TaskItem>? = null,
    val todayTotal: Int = 0,
    val inboxTotal: Int = 0,
    val reviewTotal: Int = 0,
    /** Why the lists couldn't be read, in English ("Slipway isn't installed"…). */
    val problem: String? = null,
)

@Serializable
data class TaskItem(
    val id: String,
    val title: String,
    val project: String? = null,
    val heading: String? = null,
    /** YYYY-MM-DD. */
    val deadline: String? = null,
)

/** Added in agent 0.5.0: whether someone is at the Mac. */
@Serializable
data class PresenceStats(
    val idleSeconds: Int = 0,
    val screenLocked: Boolean = false,
    val displaysAsleep: Boolean = false,
)

/** Added in agent 0.5.0: what the Controls page shows. */
@Serializable
data class ControlsStats(
    val outputs: List<AudioDevice> = emptyList(),
    val output: String? = null,
    /** 0–1; null when the output sets its own volume. */
    val volume: Double? = null,
    val muted: Boolean? = null,
    val microphone: String? = null,
    val microphoneMuted: Boolean? = null,
    val keepAwake: Boolean = false,
)

@Serializable
data class AudioDevice(val id: String, val name: String)

@Serializable
data class StatsMessage(
    val timestamp: Long,
    val cpu: CpuStats,
    val memory: MemoryStats,
    val gpu: GpuStats? = null,
    val network: NetworkStats,
    val disks: List<DiskStats> = emptyList(),
    val thermal: ThermalStats? = null,
    val power: PowerStats? = null,
    val nowPlaying: NowPlayingStats? = null,
    val claude: ClaudeStats? = null,
    val gemini: GeminiStats? = null,
    val tasks: TasksStats? = null,
    val presence: PresenceStats? = null,
    val controls: ControlsStats? = null,
    val timeMachine: TimeMachineStats? = null,
    /** Added in agent 0.8.0: what needs a look on the Mac right now. */
    val alerts: List<MacAlert> = emptyList(),
)

@Serializable
data class MacAlert(
    /** Stable while it lasts: "heat", "disk:Macintosh HD"… */
    val id: String,
    /** "heat", "disk", "swap" or "backup". */
    val kind: String,
    val name: String? = null,
    /** heat: °C; disk: percent free; swap: bytes added in 10 minutes. */
    val value: Double? = null,
)

/** Added in agent 0.8.0: the last hour of one metric, and the processes that use it most. */
@Serializable
data class DetailsMessage(
    val metric: String,
    /** Unix time in milliseconds of each point, oldest first. */
    val times: List<Long> = emptyList(),
    /** One line, or two for network (down, then up). */
    val series: List<List<Double>> = emptyList(),
    /** Null when macOS doesn't split this metric by process. */
    val processes: List<ProcessUsage>? = null,
)

@Serializable
data class ProcessUsage(val id: Int, val name: String, val value: Double, val canQuit: Boolean = false)

@Serializable
data class ActionResultMessage(val id: String, val ok: Boolean, val message: String? = null)

@Serializable
data class ErrorMessage(val message: String)

/** Everything the agent can send, after dispatching on the `type` field. */
sealed interface AgentMessage {
    data class Hello(val value: HelloMessage) : AgentMessage
    data class Stats(val value: StatsMessage) : AgentMessage
    data class ActionResult(val value: ActionResultMessage) : AgentMessage
    data class Details(val value: DetailsMessage) : AgentMessage
    data class Error(val value: ErrorMessage) : AgentMessage
}

object MessageCodec {
    private val json = Json { ignoreUnknownKeys = true }

    /** Returns null for malformed JSON or message types this version doesn't know. */
    fun decode(text: String): AgentMessage? = try {
        val element = json.parseToJsonElement(text).jsonObject
        when (element["type"]?.jsonPrimitive?.content) {
            "hello" -> AgentMessage.Hello(json.decodeFromJsonElement(HelloMessage.serializer(), element))
            "stats" -> AgentMessage.Stats(json.decodeFromJsonElement(StatsMessage.serializer(), element))
            "actionResult" -> AgentMessage.ActionResult(
                json.decodeFromJsonElement(ActionResultMessage.serializer(), element)
            )
            "details" -> AgentMessage.Details(json.decodeFromJsonElement(DetailsMessage.serializer(), element))
            "error" -> AgentMessage.Error(json.decodeFromJsonElement(ErrorMessage.serializer(), element))
            else -> null
        }
    } catch (exception: Exception) {
        null
    }

    fun auth(token: String): String = encode(buildJsonObject {
        put("type", "auth")
        put("token", token)
    })

    fun runAction(actionId: String): String = encode(buildJsonObject {
        put("type", "runAction")
        put("id", actionId)
    })

    fun reorderActions(ids: List<String>): String = encode(buildJsonObject {
        put("type", "reorderActions")
        put("ids", JsonArray(ids.map(::JsonPrimitive)))
    })

    /** Brings the session's terminal tab forward on the Mac (agent 0.5.0). */
    fun focusSession(sessionId: String): String = encode(buildJsonObject {
        put("type", "focusSession")
        put("id", sessionId)
    })

    /** Tells the Mac which phone this is (agent 0.8.0). */
    fun panel(name: String): String = encode(buildJsonObject {
        put("type", "panel")
        put("name", name)
    })

    fun details(metric: String): String = encode(buildJsonObject {
        put("type", "details")
        put("name", metric)
    })

    fun quitProcess(processId: Int): String = encode(buildJsonObject {
        put("type", "quitProcess")
        put("id", processId.toString())
    })

    fun completeTask(taskId: String): String = encode(buildJsonObject {
        put("type", "completeTask")
        put("id", taskId)
    })

    fun reopenTask(taskId: String): String = encode(buildJsonObject {
        put("type", "reopenTask")
        put("id", taskId)
    })

    /** One change on the Controls page; only the field the control uses is sent. */
    fun control(name: String, on: Boolean? = null, level: Double? = null, device: String? = null): String =
        encode(buildJsonObject {
            put("type", "control")
            put("name", name)
            on?.let { put("on", it) }
            level?.let { put("level", it) }
            device?.let { put("device", it) }
        })

    private fun encode(message: JsonObject): String = message.toString()
}
