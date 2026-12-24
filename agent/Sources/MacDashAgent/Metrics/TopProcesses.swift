// The heaviest processes, as `top` counts them: it may read every process (it runs as
// root), its CPU is measured over a second, and its memory is Activity Monitor's figure.
// Only read while the phone shows a metric's details.

import AppKit
import Darwin
import Foundation
import ProcessKit

nonisolated enum TopProcesses {
    static let limit = 5

    struct Row: Equatable {
        let pid: pid_t
        let value: Double
        let command: String
    }

    static func read(_ metric: DetailMetric) async -> [ProcessUsage]? {
        let key: String
        switch metric {
        case .cpu: key = "cpu"
        case .memory: key = "mem"
        case .power: key = "power"
        case .gpu, .network: return nil
        }
        // CPU and power are rates: the first sample is since launch, the second is the last second.
        let samples = metric == .memory ? "1" : "2"
        let options = Shell.Options(environment: ["LC_ALL": "C"], timeout: .seconds(8))
        guard let output = try? await Shell.run("/usr/bin/top",
                                                ["-l", samples, "-s", "1", "-n", "\(limit + 3)", "-o", key,
                                                 "-stats", "pid,\(key),command"], options: options),
              output.succeeded else { return nil }
        return parse(output.text).filter { $0.command != "top" }.prefix(limit).map { row in
            let app = NSRunningApplication(processIdentifier: row.pid)
            let path = ProcessList.path(of: row.pid)
            // top cuts names at 16 characters.
            let name = app?.localizedName
                ?? (row.command.count >= 15 ? path.map { ($0 as NSString).lastPathComponent } : nil)
                ?? row.command
            return ProcessUsage(id: row.pid, name: name, value: row.value,
                                canQuit: canQuit(pid: row.pid, path: path, app: app))
        }
    }

    /// The rows under the last header: `top -l 2` prints two tables.
    static func parse(_ output: String) -> [Row] {
        let lines = output.split(whereSeparator: \.isNewline)
        guard let header = lines.lastIndex(where: { $0.hasPrefix("PID") }) else { return [] }
        return lines[(header + 1)...].compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let pid = pid_t(parts[0]), let value = number(parts[1]) else { return nil }
            return Row(pid: pid, value: value, command: parts[2].trimmingCharacters(in: .whitespaces))
        }
    }

    /// "90.3", "1073M", "2G+": top's sizes are in 1024s.
    static func number(_ text: Substring) -> Double? {
        let digits = text.prefix { $0.isNumber || $0 == "." }
        guard let value = Double(digits) else { return nil }
        switch text.dropFirst(digits.count).first {
        case "K": return value * 1024
        case "M": return value * 1_048_576
        case "G": return value * 1_073_741_824
        default: return value
        }
    }

    // MARK: - Quitting

    /// The owner's own apps and tools; never macOS's own processes, the Finder or MacDash itself.
    static func canQuit(pid: pid_t, path: String?, app: NSRunningApplication?) -> Bool {
        guard pid > 1, pid != getpid(), let path, owner(of: pid) == getuid() else { return false }
        if let app, app.activationPolicy == .regular { return app.bundleIdentifier != "com.apple.finder" }
        return !path.hasPrefix("/System/") && !path.hasPrefix("/usr/") && !path.hasPrefix("/sbin/")
    }

    /// Asks the process to end: an app can still ask about unsaved work. `path` is what the phone was
    /// shown, so a process id used again by another program isn't touched.
    static func quit(pid: pid_t, path: String) -> ActionOutcome {
        guard ProcessList.path(of: pid) == path else { return .failure("That process is gone") }
        let app = NSRunningApplication(processIdentifier: pid)
        guard canQuit(pid: pid, path: path, app: app) else { return .failure("This process can't be quit from here") }
        let asked = app.map { $0.terminate() } ?? (kill(pid, SIGTERM) == 0)
        return asked ? .success : .failure("Couldn't quit it")
    }

    private static func owner(of pid: pid_t) -> uid_t? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return info.pbi_uid
    }
}
