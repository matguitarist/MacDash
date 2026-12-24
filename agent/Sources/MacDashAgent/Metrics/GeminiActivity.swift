// Gemini / Antigravity activity on this Mac, read from its local state:
//   ~/.gemini/antigravity-cli/ and ~/.gemini/antigravity/
//   - conversation_summaries.db: titles, workspaces, running/idle state
//   - brain/<conversation-id>/.system_generated/logs/transcript.jsonl: models and token counts
// Read-only and incremental: each scan reads only the bytes added to transcripts
// since the last one. Prompts and replies never leave the Mac.

import Foundation
import os
import SQLite3

nonisolated final class GeminiBox: Sendable {
    private let state = OSAllocatedUnfairLock<GeminiStats?>(initialState: nil)
    var value: GeminiStats? { state.withLock { $0 } }
    func set(_ value: GeminiStats?) { state.withLock { $0 = value } }
}

actor GeminiScanner {
    /// Sessions touched this recently are listed.
    private static let activeWindow: TimeInterval = 30 * 60
    private static let maxSessions = 8
    private static let chunkSize = 4 << 20

    private struct Usage {
        var model: String
        var input = 0
        var output = 0
        var cacheRead = 0
    }

    private struct FileState {
        var offset: UInt64 = 0
        var remainder = Data()
        var model: String?
        var lastActivity: Date?
        var lastStepType: String?
        var lastStepStatus: String?
        var lastHasToolCalls = false
        /// Today's usage per step_index: each PLANNER_RESPONSE step counts once.
        var usageToday: [Int: Usage] = [:]
        var day: String = ""
    }

    private struct SummaryRow {
        let id: String
        let title: String
        let project: String
        let isWorking: Bool
        let isSubagent: Bool
        let isKilled: Bool
        let lastModified: Date
    }

    private let roots: [URL]
    private var files: [URL: FileState] = [:]
    private let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
    private let isoFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private let isoWhole: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    init(roots: [URL] = GeminiScanner.defaultRoots()) {
        self.roots = roots
    }

    static func defaultRoots() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini")
        return [
            home.appendingPathComponent("antigravity-cli"),
            home.appendingPathComponent("antigravity"),
        ]
    }

    func scan(now: Date = Date(), limits: GeminiLimits? = nil) -> GeminiStats? {
        let fm = FileManager.default
        let existingRoots = roots.filter { fm.fileExists(atPath: $0.path) }
        guard !existingRoots.isEmpty else { return nil }

        let today = dayFormatter.string(from: now)
        let startOfDay = Calendar.current.startOfDay(for: now)

        var summariesByID: [String: SummaryRow] = [:]
        var transcriptByID: [String: FileState] = [:]

        for root in existingRoots {
            // 1. Read recent conversation metadata from conversation_summaries.db.
            let dbURL = root.appendingPathComponent("conversation_summaries.db")
            for row in readSummaries(dbURL: dbURL) {
                if let existing = summariesByID[row.id], existing.lastModified >= row.lastModified {
                    continue
                }
                summariesByID[row.id] = row
            }

            // 2. Incrementally read transcripts modified since local midnight.
            let brainDir = root.appendingPathComponent("brain")
            guard let convDirs = try? fm.contentsOfDirectory(
                at: brainDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            else { continue }

            for dir in convDirs {
                let transcript = dir
                    .appendingPathComponent(".system_generated/logs/transcript.jsonl")
                guard fm.fileExists(atPath: transcript.path) else { continue }
                let modified = (try? transcript.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate ?? .distantPast
                guard modified >= startOfDay || files[transcript] != nil else { continue }
                read(transcript, today: today)
                if let state = files[transcript] {
                    let convID = dir.lastPathComponent
                    if let existing = transcriptByID[convID],
                       (existing.lastActivity ?? .distantPast) >= (state.lastActivity ?? .distantPast) {
                        continue
                    }
                    transcriptByID[convID] = state
                }
            }
        }

        // Aggregate today's tokens across all transcripts (including subagents).
        var totals: [String: Usage] = [:]
        for state in files.values where state.day == today {
            for usage in state.usageToday.values {
                var total = totals[usage.model] ?? Usage(model: usage.model)
                total.input += usage.input
                total.output += usage.output
                total.cacheRead += usage.cacheRead
                totals[usage.model] = total
            }
        }

        // Build active sessions from DB summaries (preferred) or transcript fallback.
        var sessionsByID: [String: GeminiSession] = [:]
        for (convID, row) in summariesByID {
            guard !row.isSubagent, !row.isKilled else { continue }
            let transcript = transcriptByID[convID]
            let lastActivity = max(row.lastModified, transcript?.lastActivity ?? .distantPast)
            guard row.isWorking || now.timeIntervalSince(lastActivity) < Self.activeWindow else { continue }
            let shortID = String(convID.prefix(8))
            sessionsByID[convID] = GeminiSession(
                id: shortID,
                title: row.title.isEmpty ? "Untitled session" : row.title,
                project: row.project,
                state: row.isWorking ? "working" : "waiting",
                lastActivity: Int64(lastActivity.timeIntervalSince1970 * 1000),
                model: transcript?.model
            )
        }

        // Fallback when no DB exists (e.g. partial install or transcript-only tests).
        if summariesByID.isEmpty {
            for (convID, state) in transcriptByID {
                guard let last = state.lastActivity, now.timeIntervalSince(last) < Self.activeWindow else { continue }
                let waiting = state.lastStepType == "PLANNER_RESPONSE"
                    && state.lastStepStatus == "DONE"
                    && !state.lastHasToolCalls
                sessionsByID[convID] = GeminiSession(
                    id: String(convID.prefix(8)),
                    title: "Untitled session",
                    project: "Antigravity",
                    state: waiting ? "waiting" : "working",
                    lastActivity: Int64(last.timeIntervalSince1970 * 1000),
                    model: state.model
                )
            }
        }

        let sessions = sessionsByID.values.sorted { $0.lastActivity > $1.lastActivity }
        let byModel = totals.values
            .map { GeminiModelUsage(model: $0.model, inputTokens: $0.input, outputTokens: $0.output,
                                    cacheReadTokens: $0.cacheRead) }
            .sorted { $0.outputTokens > $1.outputTokens }

        return GeminiStats(sessions: Array(sessions.prefix(Self.maxSessions)), today: byModel, limits: limits)
    }

    // MARK: - SQLite Summaries

    private func readSummaries(dbURL: URL) -> [SummaryRow] {
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return [] }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return []
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 100)

        let sql = """
            SELECT conversation_id, title, workspace_uris, status, not_fully_idle,
                   nesting_depth, parent_conversation_id, killed, last_modified_time
            FROM conversation_summaries
            ORDER BY last_modified_time DESC
            LIMIT 64
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }

        var rows: [SummaryRow] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = columnText(stmt, 0)
            guard !id.isEmpty else { continue }
            let title = columnText(stmt, 1).trimmingCharacters(in: .whitespacesAndNewlines)
            let workspaces = columnText(stmt, 2)
            let status = columnText(stmt, 3)
            let notFullyIdle = sqlite3_column_int(stmt, 4) != 0
            let nestingDepth = sqlite3_column_int(stmt, 5)
            let parentID = columnText(stmt, 6)
            let killed = sqlite3_column_int(stmt, 7) != 0
            let modifiedText = columnText(stmt, 8)
            guard let modified = parseTimestamp(modifiedText) else { continue }

            let isWorking = status == "CASCADE_RUN_STATUS_RUNNING" || notFullyIdle
            let isSubagent = nestingDepth > 0 || !parentID.isEmpty
            rows.append(SummaryRow(
                id: id,
                title: title,
                project: Self.projectName(from: workspaces),
                isWorking: isWorking,
                isSubagent: isSubagent,
                isKilled: killed,
                lastModified: modified
            ))
        }
        return rows
    }

    private func columnText(_ stmt: OpaquePointer, _ index: Int32) -> String {
        guard let cString = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cString)
    }

    /// Extracts the folder name from `workspace_uris` (JSON array of file:// URIs).
    static func projectName(from workspaceURIs: String) -> String {
        if let data = workspaceURIs.data(using: .utf8),
           let uris = try? JSONDecoder().decode([String].self, from: data),
           let first = uris.first,
           let url = URL(string: first),
           !url.lastPathComponent.isEmpty,
           url.lastPathComponent != "/" {
            return url.lastPathComponent
        }
        return "Antigravity"
    }

    // MARK: - Incremental Transcript Reading

    private func read(_ url: URL, today: String) {
        var state = files[url] ?? FileState()
        if state.day != today {
            state.usageToday = [:]
            state.day = today
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }

        let size = (try? handle.seekToEnd()) ?? 0
        if size < state.offset { state = FileState(day: today) }
        guard size > state.offset else {
            files[url] = state
            return
        }
        try? handle.seek(toOffset: state.offset)

        while true {
            let chunk = autoreleasepool { (try? handle.read(upToCount: Self.chunkSize)) ?? Data() }
            if chunk.isEmpty { break }
            state.offset += UInt64(chunk.count)
            var buffer = state.remainder + chunk
            guard let lastNewline = buffer.lastIndex(of: 0x0A) else {
                state.remainder = buffer
                continue
            }
            state.remainder = Data(buffer[buffer.index(after: lastNewline)...])
            buffer = buffer[..<lastNewline]
            for line in buffer.split(separator: 0x0A) {
                autoreleasepool { apply(line: line, to: &state, today: today) }
            }
        }
        files[url] = state
    }

    private static let interestingTypes: [Data] = [
        "\"PLANNER_RESPONSE\"",
        "\"USER_INPUT\"",
    ].map { Data($0.utf8) }

    private func apply(line: Data, to state: inout FileState, today: String) {
        guard Self.interestingTypes.contains(where: { line.range(of: $0) != nil }),
              let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let type = object["type"] as? String
        else { return }

        let timestamp = (object["created_at"] as? String).flatMap { parseTimestamp($0) }
        if let timestamp { state.lastActivity = max(state.lastActivity ?? timestamp, timestamp) }
        state.lastStepType = type
        state.lastStepStatus = object["status"] as? String
        if let toolCalls = object["tool_calls"] as? [Any] {
            state.lastHasToolCalls = !toolCalls.isEmpty
        } else {
            state.lastHasToolCalls = false
        }

        guard type == "PLANNER_RESPONSE" else { return }
        if let model = object["model"] as? String, !model.isEmpty {
            state.model = model
        }

        guard let timestamp, dayFormatter.string(from: timestamp) == today,
              let stepIndex = object["step_index"] as? Int
        else { return }

        let input = object["input_tokens"] as? Int ?? 0
        let output = object["output_tokens"] as? Int ?? 0
        let cacheRead = object["cache_read_tokens"] as? Int ?? 0
        guard input > 0 || output > 0 || cacheRead > 0 else { return }

        state.usageToday[stepIndex] = Usage(
            model: state.model ?? "unknown",
            input: input,
            output: output,
            cacheRead: cacheRead
        )
    }

    /// Parses both ISO-8601 (`2026-12-05T01:16:43Z`) and SQLite datetime (`2026-12-05 01:17:28.352554+00:00`).
    func parseTimestamp(_ raw: String) -> Date? {
        let normalized = raw.replacingOccurrences(of: " ", with: "T")
        return isoFractional.date(from: normalized) ?? isoWhole.date(from: normalized)
    }
}

/// Reads account quota groups from `agy usage --json` (Gemini Models + Claude and GPT models).
nonisolated enum AgyUsageCLI {
    static let candidates = ["~/.local/bin/agy", "/opt/homebrew/bin/agy", "/usr/local/bin/agy"]

    static var path: String? {
        candidates.map { ($0 as NSString).expandingTildeInPath }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private struct Response: Decodable {
        struct Command: Decodable {
            struct DataPayload: Decodable {
                let groups: [Group]
            }
            let data: DataPayload?
        }
        struct Group: Decodable {
            let name: String
            let buckets: [Bucket]
        }
        struct Bucket: Decodable {
            let window: String
            let remaining_fraction: Double
            let reset_time: String?
        }
        let command: Command?
    }

    static func decode(_ data: Data, now: Date = Date()) -> GeminiLimits? {
        guard let decoded = try? JSONDecoder().decode(Response.self, from: data),
              let rawGroups = decoded.command?.data?.groups,
              !rawGroups.isEmpty
        else { return nil }

        let isoFractional = ISO8601DateFormatter()
        isoFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoWhole = ISO8601DateFormatter()
        isoWhole.formatOptions = [.withInternetDateTime]

        func parseReset(_ raw: String?) -> Int64 {
            guard let raw, !raw.isEmpty,
                  let date = isoFractional.date(from: raw) ?? isoWhole.date(from: raw) else { return 0 }
            let ms = Int64(date.timeIntervalSince1970 * 1000)
            return ms > 0 ? ms : 0
        }

        func window(from bucket: Response.Bucket?) -> ClaudeLimitWindow? {
            guard let bucket else { return nil }
            let used = min(max((1.0 - bucket.remaining_fraction) * 100.0, 0.0), 100.0)
            return ClaudeLimitWindow(usedPercent: used, resetsAt: parseReset(bucket.reset_time))
        }

        let groups = rawGroups.compactMap { group -> GeminiLimitGroup? in
            let fiveHour = window(from: group.buckets.first { $0.window == "5h" })
            let week = window(from: group.buckets.first { $0.window == "weekly" })
            guard fiveHour != nil || week != nil else { return nil }
            return GeminiLimitGroup(name: group.name, fiveHour: fiveHour, week: week)
        }
        guard !groups.isEmpty else { return nil }
        return GeminiLimits(groups: groups, readAt: Int64(now.timeIntervalSince1970 * 1000))
    }

    static func fetch() async -> GeminiLimits? {
        guard let path else { return nil }
        switch await Tool.run(path, ["usage", "--json"], timeout: .seconds(15), name: "Antigravity") {
        case .success(let data): return decode(data)
        case .failure: return nil
        }
    }
}

/// Scans local Antigravity state every 5 s and refreshes `agy usage --json` every 60 s while a panel is
/// connected (every 10 min while nobody is at the Mac).
final class GeminiMonitor {
    private static let interval: Duration = .seconds(5)
    private nonisolated static let limitsInterval: TimeInterval = 60
    private nonisolated static let awayLimitsInterval: TimeInterval = 600
    private let scanner = GeminiScanner()
    private let box: GeminiBox
    private var task: Task<Void, Never>?

    init(box: GeminiBox) {
        self.box = box
    }

    func start() {
        guard task == nil else { return }
        let scanner = scanner
        let box = box
        task = Task.detached(priority: .utility) {
            var cachedLimits: GeminiLimits?
            var lastLimitsFetch: Date = .distantPast
            var lastStates: [String: String]?
            while !Task.isCancelled {
                let now = Date()
                let age = now.timeIntervalSince(lastLimitsFetch)
                if age >= Self.awayLimitsInterval
                    || (age >= Self.limitsInterval && !PresenceSampler.sample().isAway) {
                    if let fresh = await AgyUsageCLI.fetch() {
                        cachedLimits = fresh
                    }
                    lastLimitsFetch = Date()
                }
                var stats = await scanner.scan(limits: cachedLimits)
                // If any session just finished its turn (working -> waiting), refresh quota immediately.
                if let sessions = stats?.sessions {
                    let newlyWaiting = lastStates != nil && sessions.contains {
                        $0.state == "waiting" && lastStates?[$0.id] == "working"
                    }
                    lastStates = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0.state) })
                    if newlyWaiting, let fresh = await AgyUsageCLI.fetch() {
                        cachedLimits = fresh
                        lastLimitsFetch = Date()
                        stats = await scanner.scan(limits: cachedLimits)
                    }
                }
                guard !Task.isCancelled else { return }
                box.set(stats)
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
