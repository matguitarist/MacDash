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
)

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
)

@Serializable
data class ActionResultMessage(val id: String, val ok: Boolean, val message: String? = null)

@Serializable
data class ErrorMessage(val message: String)

/** Everything the agent can send, after dispatching on the `type` field. */
sealed interface AgentMessage {
    data class Hello(val value: HelloMessage) : AgentMessage
    data class Stats(val value: StatsMessage) : AgentMessage
    data class ActionResult(val value: ActionResultMessage) : AgentMessage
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

    private fun encode(message: JsonObject): String = message.toString()
}
