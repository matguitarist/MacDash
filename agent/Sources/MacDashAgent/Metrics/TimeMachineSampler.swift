// Time Machine's last backup and whether one is running now.
// The preferences file is readable without sudo; `tmutil status -X` tells what is running.
// Refreshed in the background at most every 30 s, so the stats loop never waits for tmutil.

import Foundation

nonisolated final class TimeMachineSampler: @unchecked Sendable {
    static let preferencesPath = "/Library/Preferences/com.apple.TimeMachine.plist"
    static let refreshInterval: TimeInterval = 30

    private let lock = NSLock()
    private var cached: TimeMachineStats?
    private var lastRefresh = Date.distantPast
    private var refreshing = false

    /// The last known value; starts a refresh when it is older than 30 s.
    func sample() -> TimeMachineStats? {
        let start: Bool = lock.withLock {
            guard !refreshing, Date().timeIntervalSince(lastRefresh) >= Self.refreshInterval else { return false }
            refreshing = true
            return true
        }
        if start {
            DispatchQueue.global(qos: .utility).async { [self] in
                let value = Self.read()
                lock.withLock {
                    cached = value
                    lastRefresh = Date()
                    refreshing = false
                }
            }
        }
        return lock.withLock { cached }
    }

    private static func read() -> TimeMachineStats? {
        let status = run(["status", "-X"])
        let prefs = (NSDictionary(contentsOfFile: preferencesPath) as? [String: Any])
            ?? (try? Data(contentsOf: URL(fileURLWithPath: preferencesPath)))
                .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
        if let prefs { return stats(prefs: prefs, status: status) }
        // Without Full Disk Access the plist can't be read: use the newest local snapshot instead.
        let snapshots = run(["listlocalsnapshotdates", "/"]).map { parseSnapshotDates(String(decoding: $0, as: UTF8.self)) } ?? []
        let name = run(["destinationinfo", "-X"]).flatMap(parseDestinationName)
        return fallbackStats(snapshots: snapshots, destination: name, status: status)
    }

    private static func run(_ arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tmutil")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        do { try process.run() } catch { return nil }
        // tmutil can wait forever for a privacy permission the agent doesn't have.
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: timeout)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timeout.cancel()
        return process.terminationStatus == 0 ? data : nil
    }

    // MARK: - Fallback parsing (pure, for tests)

    /// Dates from `tmutil listlocalsnapshotdates /`: a header line, then yyyy-MM-dd-HHmmss in local time.
    static func parseSnapshotDates(_ output: String, timeZone: TimeZone = .current) -> [Date] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return output.split(whereSeparator: \.isNewline)
            .compactMap { formatter.date(from: $0.trimmingCharacters(in: .whitespaces)) }
    }

    /// The first destination's Name from `tmutil destinationinfo -X`.
    static func parseDestinationName(_ data: Data) -> String? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let list = plist["Destinations"] as? [[String: Any]]
        else { return nil }
        return list.first?["Name"] as? String
    }

    /// Nil when there is no destination and no snapshot (Time Machine isn't set up).
    static func fallbackStats(snapshots: [Date], destination: String?, status: Data?) -> TimeMachineStats? {
        guard destination != nil || !snapshots.isEmpty else { return nil }
        let state = status.flatMap(parseStatus)
        let running = state?.running ?? false
        return TimeMachineStats(lastBackup: snapshots.max()?.timeIntervalSince1970,
                                running: running,
                                progress: running ? state?.progress : nil,
                                failed: false,
                                destination: destination)
    }

    // MARK: - Parsing (pure, for tests)

    /// Combines the preferences and `tmutil status -X` output. Nil when Time Machine isn't set up.
    static func stats(prefs: [String: Any], status: Data?) -> TimeMachineStats? {
        guard let backup = parsePrefs(prefs) else { return nil }
        let state = status.flatMap(parseStatus)
        return TimeMachineStats(lastBackup: backup.lastBackup,
                                running: state?.running ?? false,
                                progress: (state?.running ?? false) ? state?.progress : nil,
                                failed: backup.failed,
                                destination: backup.destination)
    }

    struct Backup: Equatable {
        let lastBackup: Double?
        let failed: Bool
        let destination: String?
    }

    /// The destination with the newest snapshot (or, without any snapshot, the first one).
    static func parsePrefs(_ prefs: [String: Any]) -> Backup? {
        guard let destinations = prefs["Destinations"] as? [[String: Any]], !destinations.isEmpty else { return nil }
        func newest(_ d: [String: Any]) -> Date? { (d["SnapshotDates"] as? [Date])?.max() }
        let best = destinations.max { (newest($0) ?? .distantPast) < (newest($1) ?? .distantPast) } ?? destinations[0]
        let result = (best["RESULT"] as? Int) ?? (best["RESULT"] as? NSNumber)?.intValue ?? 0
        return Backup(lastBackup: newest(best)?.timeIntervalSince1970,
                      failed: result != 0,
                      destination: best["LastKnownVolumeName"] as? String)
    }

    struct Status: Equatable {
        let running: Bool
        let progress: Double?
    }

    static func parseStatus(_ data: Data) -> Status? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        let running = (plist["Running"] as? NSNumber)?.boolValue ?? false
        var progress: Double?
        if let percent = (plist["Percent"] as? NSNumber)?.doubleValue, percent >= 0 {
            progress = min(1, percent > 1 ? percent / 100 : percent)
        }
        return Status(running: running, progress: progress)
    }
}
