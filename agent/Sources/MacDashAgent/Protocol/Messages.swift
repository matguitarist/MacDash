// Messages exchanged with the phone panel over WebSocket (JSON text frames).
// Keep in sync with PROTOCOL.md and the Kotlin models in the panel app.

import Foundation

/// Bumped whenever a message shape changes in a non-backward-compatible way.
nonisolated let protocolVersion = 1

// MARK: - Agent → Phone

nonisolated struct HelloMessage: Encodable, Sendable {
    let type = "hello"
    let protocolVersion: Int
    let hostName: String
    let agentVersion: String
    let actions: [ActionInfo]
}

/// What the phone needs to draw a button. The command itself never leaves the Mac.
nonisolated struct ActionInfo: Encodable, Sendable {
    let id: String
    let title: String
    let icon: String
}

nonisolated struct StatsMessage: Encodable, Sendable {
    let type = "stats"
    /// Unix time in milliseconds.
    let timestamp: Int64
    let cpu: CPUStats
    let memory: MemoryStats
    let gpu: GPUStats?
    let network: NetworkStats
    let disks: [DiskStats]
    /// Added in agent 0.2.0. Omitted when the Mac has no readable sensors.
    let thermal: ThermalStats?
    /// Added in agent 0.2.0. Omitted when the Mac reports no power.
    let power: PowerStats?
    /// Added in agent 0.3.0. Omitted when Music and Spotify play nothing.
    let nowPlaying: NowPlayingStats?
    /// Added in agent 0.3.0. Claude Code sessions and today's tokens.
    let claude: ClaudeStats?
    /// Added in agent 0.6.0. Gemini / Antigravity sessions and today's tokens.
    let gemini: GeminiStats?
    /// Added in agent 0.5.0. The owner's lists in Slipway; omitted until the first read.
    let tasks: TasksStats?
    /// Added in agent 0.5.0. Whether someone is at the Mac.
    let presence: PresenceStats?
    /// Added in agent 0.5.0. Sound output, microphone and keep-awake, for the Controls page.
    let controls: ControlsStats?
    /// Added in agent 0.7.0. Omitted when Time Machine isn't set up.
    let timeMachine: TimeMachineStats?
    /// Added in agent 0.8.0. What needs a look on the Mac right now; empty when all is well.
    let alerts: [MacAlert]?
}

/// Something past its limit on the Mac. It stays in the stats until it's over.
nonisolated struct MacAlert: Encodable, Sendable, Equatable {
    enum Kind: String, Encodable, Sendable { case heat, disk, swap, backup }
    /// Stable while it lasts: "heat", "disk:Macintosh HD", "swap", "backup".
    let id: String
    let kind: Kind
    /// `disk`: the volume; `backup`: the backup disk.
    let name: String?
    /// `heat`: °C of the chip; `disk`: percent free; `swap`: bytes added in 10 minutes.
    let value: Double?
}

nonisolated struct TimeMachineStats: Encodable, Sendable, Equatable {
    /// Unix time in seconds of the newest successful backup.
    let lastBackup: Double?
    let running: Bool
    /// 0–1; omitted while unknown.
    let progress: Double?
    /// The last attempt failed.
    let failed: Bool
    let destination: String?
}

nonisolated struct CPUStats: Encodable, Sendable {
    /// Average busy percentage across all cores (0–100).
    let total: Double
    /// Busy percentage per core (0–100).
    let cores: [Double]
}

nonisolated struct MemoryStats: Encodable, Sendable {
    let usedBytes: UInt64
    let totalBytes: UInt64
    let compressedBytes: UInt64
    let swapUsedBytes: UInt64
}

nonisolated struct GPUStats: Encodable, Sendable {
    /// Device utilization percentage (0–100) as reported by IOAccelerator.
    let utilization: Double
}

nonisolated struct NetworkStats: Encodable, Sendable {
    let receivedBytesPerSecond: UInt64
    let sentBytesPerSecond: UInt64
    /// IPv4 address of the primary interface, if any.
    let localAddress: String?
}

nonisolated struct DiskStats: Encodable, Sendable {
    let name: String
    let usedBytes: UInt64
    let totalBytes: UInt64
    /// Not sent: a full disk nobody can write to (a disk image, NTFS) is no reason for an alert.
    var isReadOnly = false

    private enum CodingKeys: CodingKey { case name, usedBytes, totalBytes }
}

nonisolated struct ThermalStats: Encodable, Sendable {
    /// Hottest on-die sensor of the Apple silicon chip, °C.
    let socCelsius: Double?
    /// SSD (NAND) temperature, °C.
    let ssdCelsius: Double?
    /// macOS thermal pressure: "nominal", "fair", "serious" or "critical".
    let state: String
}

nonisolated struct PowerStats: Encodable, Sendable {
    /// Whole-Mac power draw (SMC PSTR), watts.
    let systemWatts: Double?
    /// GPU power (IOReport "GPU Energy"), watts.
    let gpuWatts: Double?
}

nonisolated struct NowPlayingStats: Encodable, Sendable {
    /// "Music" or "Spotify".
    let app: String
    let title: String
    let artist: String?
    let album: String?
    let isPlaying: Bool
    let durationSeconds: Double?
    let positionSeconds: Double?
    /// Spotify only: an https image URL the phone can load.
    let artworkURL: String?
}

nonisolated struct ClaudeStats: Encodable, Sendable {
    /// Sessions active in the last 30 minutes, most recent first (at most 8).
    let sessions: [ClaudeSession]
    /// Tokens since local midnight, per model.
    let today: [ClaudeModelUsage]
    /// The plan's 5-hour and weekly limits, as Claude Code last reported them.
    let limits: ClaudeLimits?
}

nonisolated struct ClaudeLimits: Encodable, Sendable, Equatable {
    let fiveHour: ClaudeLimitWindow?
    let week: ClaudeLimitWindow?
    /// When Claude Code last reported them. Unix time in milliseconds.
    let readAt: Int64
}

nonisolated struct ClaudeLimitWindow: Encodable, Sendable, Equatable {
    /// 0–100.
    let usedPercent: Double
    /// When the window starts over. Unix time in milliseconds.
    let resetsAt: Int64
}

nonisolated struct ClaudeSession: Encodable, Sendable {
    /// First 8 characters of the session id.
    let id: String
    let title: String
    /// Folder name of the session's working directory.
    let project: String
    /// "working" (Claude's turn) or "waiting" (Claude finished: your turn).
    let state: String
    /// Unix time in milliseconds.
    let lastActivity: Int64
    let model: String?
}

nonisolated struct ClaudeModelUsage: Encodable, Sendable {
    let model: String
    let inputTokens: Int
    let outputTokens: Int
    let cacheReadTokens: Int
    let cacheWriteTokens: Int
}

nonisolated struct GeminiStats: Encodable, Sendable {
    /// Sessions active in the last 30 minutes, most recent first (at most 8).
    let sessions: [GeminiSession]
    /// Tokens since local midnight, per model.
    let today: [GeminiModelUsage]
    /// Account quota groups from `agy usage --json` (Gemini Models, Claude and GPT models).
    let limits: GeminiLimits?
}

nonisolated struct GeminiLimits: Encodable, Sendable, Equatable {
    let groups: [GeminiLimitGroup]
    /// When `agy usage --json` last reported them. Unix time in milliseconds.
    let readAt: Int64
}

nonisolated struct GeminiLimitGroup: Encodable, Sendable, Equatable {
    let name: String
    let fiveHour: ClaudeLimitWindow?
    let week: ClaudeLimitWindow?
}

nonisolated struct GeminiSession: Encodable, Sendable {
    /// First 8 characters of the conversation id.
    let id: String
    let title: String
    /// Folder name of the session's workspace.
    let project: String
    /// "working" (agent's turn) or "waiting" (idle: your turn).
    let state: String
    /// Unix time in milliseconds.
    let lastActivity: Int64
    let model: String?
}

nonisolated struct GeminiModelUsage: Encodable, Sendable {
    let model: String
    let inputTokens: Int
    let outputTokens: Int
    let cacheReadTokens: Int
}

nonisolated struct TasksStats: Encodable, Sendable, Equatable {
    /// At most 30 of each, in Slipway's order. `today` holds the tasks on Now.
    let today: [TaskItem]
    let inbox: [TaskItem]
    /// Added in agent 0.8.0. Tasks an agent finished, waiting for the owner; the phone only shows them.
    let review: [TaskItem]
    let todayTotal: Int
    let inboxTotal: Int
    let reviewTotal: Int
    /// Why the lists couldn't be read: "Slipway isn't installed", or the command's own error.
    let problem: String?

    static func failed(_ problem: String) -> TasksStats {
        TasksStats(today: [], inbox: [], review: [], todayTotal: 0, inboxTotal: 0, reviewTotal: 0, problem: problem)
    }
}

/// One task as `slipway tasks list --json` gives it; only what the phone shows is kept.
nonisolated struct TaskItem: Codable, Sendable, Equatable {
    let id: String
    let title: String
    let project: String?
    let heading: String?
    /// YYYY-MM-DD.
    let deadline: String?
}

nonisolated struct PresenceStats: Encodable, Sendable {
    /// Seconds since the last keyboard, mouse or trackpad event.
    let idleSeconds: Int
    let screenLocked: Bool
    let displaysAsleep: Bool

    /// Nobody can see the Mac's screen, so the phone rests too: everything can slow down.
    var isAway: Bool { screenLocked || displaysAsleep }
}

nonisolated struct ControlsStats: Encodable, Sendable {
    /// Devices that can play sound, as the Sound menu lists them.
    let outputs: [AudioDeviceInfo]
    /// The current output's id.
    let output: String?
    /// 0–1; omitted when the device sets its own volume (most HDMI displays).
    let volume: Double?
    let muted: Bool?
    /// Name of the current input; omitted when the Mac has no microphone.
    let microphone: String?
    let microphoneMuted: Bool?
    /// The Mac doesn't sleep on its own while this is on (set from the phone).
    let keepAwake: Bool
}

nonisolated struct AudioDeviceInfo: Encodable, Sendable, Equatable {
    /// Core Audio's device UID: stable across restarts.
    let id: String
    let name: String
}

nonisolated struct ActionResultMessage: Encodable, Sendable {
    let type = "actionResult"
    let id: String
    let ok: Bool
    let message: String?
}

/// Answer to `details` (agent 0.8.0): the last hour of one metric, and who uses it most.
nonisolated struct DetailsMessage: Encodable, Sendable {
    let type = "details"
    /// cpu, memory, gpu, power or network.
    let metric: String
    /// Unix time in milliseconds of each point, oldest first, 10 s apart while a panel is connected.
    let times: [Int64]
    /// One line, or two for network (down, then up), each as long as `times`.
    let series: [[Double]]
    /// At most 5, heaviest first. Omitted for gpu and network, which macOS doesn't split by process here.
    let processes: [ProcessUsage]?
}

nonisolated struct ProcessUsage: Encodable, Sendable, Equatable {
    let id: Int32
    let name: String
    /// cpu: percent of one core; memory: bytes; power: macOS's energy impact.
    let value: Double
    /// The owner's own process, which the phone may quit.
    let canQuit: Bool
}

nonisolated struct ErrorMessage: Encodable, Sendable {
    let type = "error"
    let message: String
}

// MARK: - Phone → Agent

/// Every incoming message has a `type`; the rest depends on it.
nonisolated struct IncomingEnvelope: Decodable {
    let type: String
    /// `auth`: pairing token (required for non-USB connections).
    let token: String?
    /// `runAction`: the action ID to run.
    let id: String?
    /// `reorderActions`: every action ID, in the new order.
    let ids: [String]?
    /// `control`: which one (output, volume, mute, microphone, keepAwake, lockScreen, sleepDisplays).
    /// `panel`: the phone's name. `details`: the metric.
    let name: String?
    /// `control`: mute, microphone, keepAwake.
    let on: Bool?
    /// `control`: volume, 0–1.
    let level: Double?
    /// `control`: output, a device id from `controls.outputs`.
    let device: String?
}

// MARK: - Encoding helper

nonisolated enum MessageCoder {
    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()

    static func encode<T: Encodable>(_ message: T) -> Data? {
        try? encoder.encode(message)
    }

    static func decodeIncoming(_ data: Data) -> IncomingEnvelope? {
        try? decoder.decode(IncomingEnvelope.self, from: data)
    }
}
