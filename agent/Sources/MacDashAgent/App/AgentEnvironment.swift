// Where the agent listens and keeps its files. A test copy sets MACDASH_PORT and
// MACDASH_HOME, so it runs beside the installed agent without touching its files.

import Foundation

nonisolated enum AgentEnvironment {
    /// Plain WebSocket port; TLS listens on the next one.
    static let port: UInt16 = ProcessInfo.processInfo.environment["MACDASH_PORT"].flatMap(UInt16.init) ?? 8765
    static let tlsPort: UInt16 = port + 1

    /// ~/Library/Application Support/MacDash, or MACDASH_HOME.
    static let supportDirectory: URL = {
        if let home = ProcessInfo.processInfo.environment["MACDASH_HOME"], !home.isEmpty {
            return URL(fileURLWithPath: home, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacDash", isDirectory: true)
    }()
}
