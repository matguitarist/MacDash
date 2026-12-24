// Claude Code activity on this Mac, read from its session logs:
//   ~/.claude/projects/<project>/<session>.jsonl, one JSON object per line.
// Read-only, and incremental: each scan reads only the bytes added since the
// last one. The plan's 5-hour and weekly limits come from the file Slipway's
// status line hook (`slipway usage-hook`) keeps, ~/.claude/slipway/limits.json.
// Subagents log to <session>/subagents/*.jsonl; their tokens count, their state doesn't.
// Only titles, project folder names, states and token counts leave the Mac;
// prompts and replies are never sent.

import Foundation
import os

nonisolated final class ClaudeBox: Sendable {
    private let state = OSAllocatedUnfairLock<ClaudeStats?>(initialState: nil)
    var value: ClaudeStats? { state.withLock { $0 } }
    func set(_ value: ClaudeStats?) { state.withLock { $0 = value } }
}

actor ClaudeScanner {
    /// Sessions touched this recently are listed.
    private static let activeWindow: TimeInterval = 30 * 60
    private static let maxSessions = 8
    private static let chunkSize = 4 << 20

    private struct Usage {
        var model: String
        var input = 0
        var output = 0
        var cacheRead = 0
        var cacheWrite = 0
    }

    private struct FileState {
        var offset: UInt64 = 0
        var remainder = Data()
        var title: String?
        var project: String?
        var model: String?
        var lastRole: String?
        var lastStopReason: String?
        var lastActivity: Date?
        /// Today's usage per API message id: a reply is logged in several
        /// entries that repeat its usage, so the last one per id counts.
        var usageToday: [String: Usage] = [:]
        var day: String = ""
    }

    private let root: URL
    private let limitsFile: URL
    private var files: [URL: FileState] = [:]
    private let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
    private let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    init(root: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects"),
         limitsFile: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/slipway/limits.json")) {
        self.root = root
        self.limitsFile = limitsFile
    }

    func scan(now: Date = Date()) -> ClaudeStats? {
        let today = dayFormatter.string(from: now)
        let startOfDay = Calendar.current.startOfDay(for: now)
        guard let projectDirs = try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return nil }

        for dir in projectDirs {
            for log in logs(in: dir) where readIfChanged(log, startOfDay: startOfDay, today: today) {
                // Only a session used today can have subagents that worked today.
                let subagents = log.deletingPathExtension().appendingPathComponent("subagents")
                for agentLog in logs(in: subagents) {
                    readIfChanged(agentLog, startOfDay: startOfDay, today: today)
                }
            }
        }

        var sessions: [ClaudeSession] = []
        var totals: [String: Usage] = [:]
        for (url, state) in files {
            if state.day == today {
                for usage in state.usageToday.values {
                    var total = totals[usage.model] ?? Usage(model: usage.model)
                    total.input += usage.input
                    total.output += usage.output
                    total.cacheRead += usage.cacheRead
                    total.cacheWrite += usage.cacheWrite
                    totals[usage.model] = total
                }
            }
            guard let last = state.lastActivity, now.timeIntervalSince(last) < Self.activeWindow else { continue }
            let waiting = state.lastRole == "assistant" && state.lastStopReason == "end_turn"
            sessions.append(ClaudeSession(id: String(url.deletingPathExtension().lastPathComponent.prefix(8)),
                                          title: state.title ?? "Untitled session",
                                          project: state.project ?? url.deletingLastPathComponent().lastPathComponent,
                                          state: waiting ? "waiting" : "working",
                                          lastActivity: Int64(last.timeIntervalSince1970 * 1000),
                                          model: state.model))
        }
        sessions.sort { $0.lastActivity > $1.lastActivity }

        let byModel = totals.values
            .map { ClaudeModelUsage(model: $0.model, inputTokens: $0.input, outputTokens: $0.output,
                                    cacheReadTokens: $0.cacheRead, cacheWriteTokens: $0.cacheWrite) }
            .sorted { $0.outputTokens > $1.outputTokens }
        return ClaudeStats(sessions: Array(sessions.prefix(Self.maxSessions)), today: byModel,
                           limits: Self.readLimits(limitsFile))
    }

    // MARK: - Limits

    /// Slipway's format: {"fiveHour":{"usedPercent":6,"resetsAt":"…Z"},"week":{…},"readAt":"…Z"}.
    private struct LimitsFile: Decodable {
        struct Window: Decodable {
            var usedPercent: Double
            var resetsAt: Date
        }
        var fiveHour: Window?
        var week: Window?
        var readAt: Date
    }

    /// nil when the file is missing or unreadable: no status line hook, or an API key with no plan limits.
    static func readLimits(_ url: URL) -> ClaudeLimits? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let file = try? decoder.decode(LimitsFile.self, from: data),
              file.fiveHour != nil || file.week != nil else { return nil }
        func ms(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970 * 1000) }
        func window(_ window: LimitsFile.Window?) -> ClaudeLimitWindow? {
            window.map { ClaudeLimitWindow(usedPercent: $0.usedPercent, resetsAt: ms($0.resetsAt)) }
        }
        return ClaudeLimits(fiveHour: window(file.fiveHour), week: window(file.week), readAt: ms(file.readAt))
    }

    // MARK: - Reading

    private static let logKeys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]

    private func logs(in directory: URL) -> [URL] {
        let entries = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(Self.logKeys), options: [.skipsHiddenFiles])
        return (entries ?? []).filter { $0.pathExtension == "jsonl" }
    }

    /// False for a log untouched since midnight: nothing for today's totals or the list.
    @discardableResult
    private func readIfChanged(_ log: URL, startOfDay: Date, today: String) -> Bool {
        let values = try? log.resourceValues(forKeys: Self.logKeys)
        let known = files[log]
        guard (values?.contentModificationDate ?? .distantPast) >= startOfDay || known != nil else { return false }
        // Most logs didn't grow since the last scan: don't even open them.
        if let known, known.day == today, let size = values?.fileSize, UInt64(size) == known.offset { return true }
        read(log, today: today)
        return true
    }

    private func read(_ url: URL, today: String) {
        var state = files[url] ?? FileState()
        if state.day != today {
            state.usageToday = [:]
            state.day = today
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }

        let size = (try? handle.seekToEnd()) ?? 0
        if size < state.offset { state = FileState(day: today) }   // rewritten: start over
        guard size > state.offset else {
            files[url] = state
            return
        }
        try? handle.seek(toOffset: state.offset)
        // A busy session's log passes 150 MB: read it in slices, not in one go.
        while true {
            let chunk = autoreleasepool { (try? handle.read(upToCount: Self.chunkSize)) ?? Data() }
            if chunk.isEmpty { break }
            state.offset += UInt64(chunk.count)
            var buffer = state.remainder + chunk
            // Keep a trailing partial line for the next slice or scan.
            guard let lastNewline = buffer.lastIndex(of: 0x0A) else {
                state.remainder = buffer
                continue
            }
            state.remainder = Data(buffer[buffer.index(after: lastNewline)...])
            buffer = buffer[..<lastNewline]
            for line in buffer.split(separator: 0x0A) {
                // JSONSerialization hands back autoreleased objects: free them per
                // line, or a 150 MB log keeps them all until the scan ends.
                autoreleasepool { apply(line: line, to: &state, today: today) }
            }
        }
        files[url] = state
    }

    private static let interestingTypes: [Data] = ["\"type\":\"assistant\"", "\"type\":\"user\"",
                                                   "\"type\":\"ai-title\""].map { Data($0.utf8) }

    private func apply(line: Data, to state: inout FileState, today: String) {
        // Most lines are tool output and request records: skip them before parsing.
        guard Self.interestingTypes.contains(where: { line.range(of: $0) != nil }),
              let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let type = object["type"] as? String
        else { return }

        if type == "ai-title" {
            if let title = object["aiTitle"] as? String, !title.isEmpty { state.title = title }
            return
        }
        // Subagents spend tokens too, but the session's state is the main thread's.
        if object["isSidechain"] as? Bool == true {
            countUsage(object, fallbackModel: nil, to: &state, today: today)
            return
        }
        // The folder the session started in names it; a later `cd` doesn't rename it.
        if state.project == nil, let cwd = object["cwd"] as? String { state.project = (cwd as NSString).lastPathComponent }

        if let timestamp = timestamp(of: object) { state.lastActivity = max(state.lastActivity ?? timestamp, timestamp) }
        state.lastRole = type

        guard type == "assistant", let message = object["message"] as? [String: Any] else { return }
        state.lastStopReason = message["stop_reason"] as? String
        if let model = message["model"] as? String, !model.hasPrefix("<") { state.model = model }

        countUsage(object, fallbackModel: state.model, to: &state, today: today)
    }

    private func timestamp(of object: [String: Any]) -> Date? {
        (object["timestamp"] as? String).flatMap { isoFormatter.date(from: $0) }
    }

    private func countUsage(_ object: [String: Any], fallbackModel: String?, to state: inout FileState, today: String) {
        guard let timestamp = timestamp(of: object), dayFormatter.string(from: timestamp) == today,
              let message = object["message"] as? [String: Any],
              let id = message["id"] as? String,
              let usage = message["usage"] as? [String: Any] else { return }
        let named = (message["model"] as? String).flatMap { $0.hasPrefix("<") ? nil : $0 }
        state.usageToday[id] = Usage(model: named ?? fallbackModel ?? "unknown",
                                     input: usage["input_tokens"] as? Int ?? 0,
                                     output: usage["output_tokens"] as? Int ?? 0,
                                     cacheRead: usage["cache_read_input_tokens"] as? Int ?? 0,
                                     cacheWrite: usage["cache_creation_input_tokens"] as? Int ?? 0)
    }
}

/// Scans every few seconds while a panel is connected.
final class ClaudeMonitor {
    private static let interval: Duration = .seconds(5)
    private let scanner = ClaudeScanner()
    private let box: ClaudeBox
    private var task: Task<Void, Never>?

    init(box: ClaudeBox) {
        self.box = box
    }

    func start() {
        guard task == nil else { return }
        let scanner = scanner
        let box = box
        task = Task.detached(priority: .utility) {
            while !Task.isCancelled {
                box.set(await scanner.scan())
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        box.set(nil)
    }
}
