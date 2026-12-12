import Foundation
import SQLite3
import Testing
@testable import MacDashAgent

/// Writes a fake Antigravity directory (`conversation_summaries.db` +
/// `brain/<id>/.system_generated/logs/transcript.jsonl`) in a temp folder.
struct GeminiScannerTests {
    let root: URL
    let brain: URL
    let dbURL: URL
    let now = ISO8601DateFormatter().date(from: "2026-12-01T20:00:00Z")!

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("macdash-gemini-\(UUID().uuidString)")
        brain = root.appendingPathComponent("brain")
        dbURL = root.appendingPathComponent("conversation_summaries.db")
        try FileManager.default.createDirectory(at: brain, withIntermediateDirectories: true)
    }

    private func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private func sqliteTime(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date).replacingOccurrences(of: "T", with: " ")
            .replacingOccurrences(of: "Z", with: "+00:00")
    }

    private func createDB(rows: [(id: String, title: String, workspace: String, status: String,
                                  notFullyIdle: Int, nestingDepth: Int, parent: String,
                                  killed: Int, secondsAgo: TimeInterval)]) throws {
        var db: OpaquePointer?
        #expect(sqlite3_open(dbURL.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }

        let schema = """
            CREATE TABLE IF NOT EXISTS conversation_summaries (
                conversation_id text PRIMARY KEY,
                title text NOT NULL DEFAULT '',
                workspace_uris text NOT NULL DEFAULT '[]',
                status text NOT NULL DEFAULT '',
                not_fully_idle numeric NOT NULL DEFAULT false,
                nesting_depth integer NOT NULL DEFAULT 0,
                parent_conversation_id text NOT NULL DEFAULT '',
                killed numeric NOT NULL DEFAULT false,
                last_modified_time datetime NOT NULL
            );
            """
        #expect(sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK)

        let insert = """
            INSERT OR REPLACE INTO conversation_summaries
            (conversation_id, title, workspace_uris, status, not_fully_idle,
             nesting_depth, parent_conversation_id, killed, last_modified_time)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
        for row in rows {
            var stmt: OpaquePointer?
            #expect(sqlite3_prepare_v2(db, insert, -1, &stmt, nil) == SQLITE_OK)
            defer { sqlite3_finalize(stmt) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            sqlite3_bind_text(stmt, 1, row.id, -1, transient)
            sqlite3_bind_text(stmt, 2, row.title, -1, transient)
            sqlite3_bind_text(stmt, 3, #"["file://\#(row.workspace)"]"#, -1, transient)
            sqlite3_bind_text(stmt, 4, row.status, -1, transient)
            sqlite3_bind_int(stmt, 5, Int32(row.notFullyIdle))
            sqlite3_bind_int(stmt, 6, Int32(row.nestingDepth))
            sqlite3_bind_text(stmt, 7, row.parent, -1, transient)
            sqlite3_bind_int(stmt, 8, Int32(row.killed))
            sqlite3_bind_text(stmt, 9, sqliteTime(now - row.secondsAgo), -1, transient)
            #expect(sqlite3_step(stmt) == SQLITE_DONE)
        }
    }

    private func plannerStep(_ index: Int, model: String = "gemini-4-neon-medium",
                             input: Int, output: Int, cache: Int, secondsAgo: TimeInterval) -> String {
        #"{"step_index":\#(index),"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(iso(now - secondsAgo))","model":"\#(model)","input_tokens":\#(input),"cache_read_tokens":\#(cache),"output_tokens":\#(output)}"#
    }

    @discardableResult
    private func writeTranscript(_ convID: String, _ lines: [String]) throws -> URL {
        let dir = brain.appendingPathComponent(convID).appendingPathComponent(".system_generated/logs")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("transcript.jsonl")
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @Test func readsRunningAndIdleSessionsWithModels() async throws {
        try createDB(rows: [
            (id: "aaaaaaaa-1111", title: "Add Gemini page", workspace: "/Users/me/Developer/MacDash",
             status: "CASCADE_RUN_STATUS_RUNNING", notFullyIdle: 1, nestingDepth: 0, parent: "", killed: 0, secondsAgo: 10),
            (id: "bbbbbbbb-2222", title: "Fix login bug", workspace: "/Users/me/Developer/Thimble",
             status: "CASCADE_RUN_STATUS_IDLE", notFullyIdle: 0, nestingDepth: 0, parent: "", killed: 0, secondsAgo: 60),
        ])
        try writeTranscript("aaaaaaaa-1111", [
            plannerStep(1, model: "gemini-4-neon-medium", input: 1000, output: 200, cache: 5000, secondsAgo: 10),
        ])
        try writeTranscript("bbbbbbbb-2222", [
            plannerStep(1, model: "gemini-3.8-flash-medium", input: 500, output: 100, cache: 2000, secondsAgo: 60),
        ])

        let stats = try #require(await GeminiScanner(roots: [root]).scan(now: now))
        #expect(stats.sessions.count == 2)
        #expect(stats.sessions[0].id == "aaaaaaaa")
        #expect(stats.sessions[0].title == "Add Gemini page")
        #expect(stats.sessions[0].project == "MacDash")
        #expect(stats.sessions[0].state == "working")
        #expect(stats.sessions[0].model == "gemini-4-neon-medium")
        #expect(stats.sessions[1].id == "bbbbbbbb")
        #expect(stats.sessions[1].state == "waiting")
        #expect(stats.sessions[1].project == "Thimble")
        #expect(stats.sessions[1].model == "gemini-3.8-flash-medium")
    }

    @Test func hidesSubagentsKilledAndOldSessionsButCountsSubagentTokens() async throws {
        try createDB(rows: [
            (id: "main1111-0000", title: "Main task", workspace: "/Users/me/Developer/MacDash",
             status: "CASCADE_RUN_STATUS_IDLE", notFullyIdle: 0, nestingDepth: 0, parent: "", killed: 0, secondsAgo: 60),
            (id: "sub11111-0000", title: "Helper", workspace: "/Users/me/Developer/MacDash",
             status: "CASCADE_RUN_STATUS_RUNNING", notFullyIdle: 1, nestingDepth: 1, parent: "main1111-0000", killed: 0, secondsAgo: 5),
            (id: "kill1111-0000", title: "Killed", workspace: "/Users/me/Developer/MacDash",
             status: "CASCADE_RUN_STATUS_IDLE", notFullyIdle: 0, nestingDepth: 0, parent: "", killed: 1, secondsAgo: 5),
            (id: "old11111-0000", title: "Old", workspace: "/Users/me/Developer/MacDash",
             status: "CASCADE_RUN_STATUS_IDLE", notFullyIdle: 0, nestingDepth: 0, parent: "", killed: 0, secondsAgo: 3 * 3600),
        ])
        try writeTranscript("main1111-0000", [
            plannerStep(1, input: 100, output: 50, cache: 500, secondsAgo: 60),
        ])
        try writeTranscript("sub11111-0000", [
            plannerStep(1, input: 200, output: 75, cache: 1000, secondsAgo: 5),
        ])

        let stats = try #require(await GeminiScanner(roots: [root]).scan(now: now))
        #expect(stats.sessions.map(\.id) == ["main1111"])
        let usage = try #require(stats.today.first)
        #expect(usage.inputTokens == 300)
        #expect(usage.outputTokens == 125)
        #expect(usage.cacheReadTokens == 1500)
    }

    @Test func readsIncrementallyAndDeduplicatesStepIndex() async throws {
        let scanner = GeminiScanner(roots: [root])
        let url = try writeTranscript("aaaaaaaa-1111", [
            plannerStep(1, input: 100, output: 50, cache: 500, secondsAgo: 60),
            plannerStep(1, input: 100, output: 50, cache: 500, secondsAgo: 59),
        ])
        var stats = try #require(await scanner.scan(now: now))
        #expect(stats.today.first?.outputTokens == 50)

        let next = plannerStep(2, input: 200, output: 80, cache: 900, secondsAgo: 5)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(next.prefix(30).utf8))
        stats = try #require(await scanner.scan(now: now))
        #expect(stats.today.first?.outputTokens == 50)

        try handle.write(contentsOf: Data((next.dropFirst(30) + "\n").utf8))
        try handle.close()
        stats = try #require(await scanner.scan(now: now))
        #expect(stats.today.first?.outputTokens == 130)
        #expect(stats.today.first?.inputTokens == 300)
        #expect(stats.today.first?.cacheReadTokens == 1400)
    }

    @Test func missingRootsMeansNoGeminiField() async {
        let missing = root.appendingPathComponent("nope")
        #expect(await GeminiScanner(roots: [missing]).scan(now: now) == nil)
    }

    @Test func decodesAgyUsageQuotaGroups() throws {
        let json = """
            {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[
              {"name":"Gemini Models","buckets":[
                {"id":"gemini-weekly","window":"weekly","remaining_fraction":0.86,"reset_time":"2026-12-10T13:20:17Z"},
                {"id":"gemini-5h","window":"5h","remaining_fraction":0.83,"reset_time":"2026-12-05T06:14:16Z"}
              ]},
              {"name":"Claude and GPT models","buckets":[
                {"id":"3p-weekly","window":"weekly","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"},
                {"id":"3p-5h","window":"5h","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"}
              ]}
            ]}}}
            """
        let limits = try #require(AgyUsageCLI.decode(Data(json.utf8), now: now))
        #expect(limits.groups.count == 2)
        #expect(limits.groups[0].name == "Gemini Models")
        #expect(abs((limits.groups[0].fiveHour?.usedPercent ?? 0) - 17.0) < 0.01)
        #expect(abs((limits.groups[0].week?.usedPercent ?? 0) - 14.0) < 0.01)
        #expect(limits.groups[0].fiveHour?.resetsAt == 1_796_451_256_000)
        #expect(limits.groups[1].name == "Claude and GPT models")
        #expect(limits.groups[1].fiveHour?.usedPercent == 0)
        #expect(limits.groups[1].fiveHour?.resetsAt == 0)
    }
}
