// Messages exchanged with the phone panel over WebSocket (JSON text frames).
// Keep in sync with PROTOCOL.md and the Kotlin models in the panel app.

import Foundation

/// Bumped whenever a message shape changes in a non-backward-compatible way.
let protocolVersion = 1

// MARK: - Agent → Phone

struct HelloMessage: Encodable {
    let type = "hello"
    let protocolVersion: Int
    let hostName: String
    let agentVersion: String
    let actions: [ActionInfo]
}

/// What the phone needs to draw a button. The command itself never leaves the Mac.
struct ActionInfo: Encodable {
    let id: String
    let title: String
    let icon: String
}

struct StatsMessage: Encodable {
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
}

struct CPUStats: Encodable {
    /// Average busy percentage across all cores (0–100).
    let total: Double
    /// Busy percentage per core (0–100).
    let cores: [Double]
}

struct MemoryStats: Encodable {
    let usedBytes: UInt64
    let totalBytes: UInt64
    let compressedBytes: UInt64
    let swapUsedBytes: UInt64
}

struct GPUStats: Encodable {
    /// Device utilization percentage (0–100) as reported by IOAccelerator.
    let utilization: Double
}

struct NetworkStats: Encodable {
    let receivedBytesPerSecond: UInt64
    let sentBytesPerSecond: UInt64
    /// IPv4 address of the primary interface, if any.
    let localAddress: String?
}

struct DiskStats: Encodable {
    let name: String
    let usedBytes: UInt64
    let totalBytes: UInt64
}

struct ThermalStats: Encodable {
    /// Hottest on-die sensor of the Apple silicon chip, °C.
    let socCelsius: Double?
    /// SSD (NAND) temperature, °C.
    let ssdCelsius: Double?
    /// macOS thermal pressure: "nominal", "fair", "serious" or "critical".
    let state: String
}

struct PowerStats: Encodable {
    /// Whole-Mac power draw (SMC PSTR), watts.
    let systemWatts: Double?
    /// GPU power (IOReport "GPU Energy"), watts.
    let gpuWatts: Double?
}

struct ActionResultMessage: Encodable {
    let type = "actionResult"
    let id: String
    let ok: Bool
    let message: String?
}

struct ErrorMessage: Encodable {
    let type = "error"
    let message: String
}

// MARK: - Phone → Agent

/// Every incoming message has a `type`; the rest depends on it.
struct IncomingEnvelope: Decodable {
    let type: String
    /// `auth`: pairing token (required for non-USB connections).
    let token: String?
    /// `runAction`: the action ID to run.
    let id: String?
}

// MARK: - Encoding helper

enum MessageCoder {
    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()

    static func encode<T: Encodable>(_ message: T) -> Data? {
        try? encoder.encode(message)
    }

    static func decodeIncoming(_ data: Data) -> IncomingEnvelope? {
        try? decoder.decode(IncomingEnvelope.self, from: data)
    }
}
