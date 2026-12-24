import Foundation
import Testing
@testable import MacDashAgent

/// Writes fake Claude Code logs in a temporary folder, shaped like the real
/// ones: one JSON object per line, assistant replies repeated per content block.
struct ClaudeScannerTests {
    let root: URL
    let project: URL
    let now = ISO8601DateFormatter().date(from: "2026-12-01T20:00:00Z")!
    var noLimits: URL { root.appendingPathComponent("no-limits.json") }

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("macdash-claude-\(UUID().uuidString)")
        project = root.appendingPathComponent("-Users-me-Developer-Demo")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    }

    private func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private func user(_ secondsAgo: TimeInterval) -> String {
        #"{"type":"user","isSidechain":false,"cwd":"/Users/me/Developer/Demo","timestamp":"\#(iso(now - secondsAgo))","message":{"role":"user","content":"hi"}}"#
    }

    private func assistant(_ id: String, stop: String?, output: Int, secondsAgo: TimeInterval,
                           sidechain: Bool = false) -> String {
        let stopReason = stop.map { "\"\($0)\"" } ?? "null"
        return #"{"type":"assistant","isSidechain":\#(sidechain),"cwd":"/Users/me/Developer/Demo","timestamp":"\#(iso(now - secondsAgo))","message":{"id":"\#(id)","model":"claude-opus-5-5","stop_reason":\#(stopReason),"usage":{"input_tokens":10,"output_tokens":\#(output),"cache_read_input_tokens":1000,"cache_creation_input_tokens":50}}}"#
    }

    private let title = #"{"type":"ai-title","aiTitle":"Fix the login bug"}"#

    private func write(_ name: String, _ lines: [String], trailingNewline: Bool = true) throws -> URL {
        let url = project.appendingPathComponent(name)
        try (lines.joined(separator: "\n") + (trailingNewline ? "\n" : "")).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @Test func endedTurnMeansWaitingOnYou() async throws {
        _ = try write("a.jsonl", [title, user(120), assistant("m1", stop: "end_turn", output: 40, secondsAgo: 60)])
        let stats = try #require(await ClaudeScanner(root: root, limitsFile: noLimits).scan(now: now))
        let session = try #require(stats.sessions.first)
        #expect(session.state == "waiting")
        #expect(session.title == "Fix the login bug")
        #expect(session.project == "Demo")
        #expect(session.model == "claude-opus-5-5")
    }

    @Test func toolUseOrUserTurnMeansWorking() async throws {
        _ = try write("a.jsonl", [user(30), assistant("m1", stop: "tool_use", output: 5, secondsAgo: 20)])
        _ = try write("b.jsonl", [assistant("m2", stop: "end_turn", output: 5, secondsAgo: 50), user(10)])
        let stats = try #require(await ClaudeScanner(root: root, limitsFile: noLimits).scan(now: now))
        #expect(stats.sessions.map(\.state) == ["working", "working"])
    }

    @Test func aReplyLoggedSeveralTimesCountsOnce() async throws {
        // Claude Code writes one line per content block, each with the reply's usage.
        _ = try write("a.jsonl", [
            assistant("m1", stop: nil, output: 300, secondsAgo: 9),
            assistant("m1", stop: "end_turn", output: 300, secondsAgo: 8),
            assistant("m2", stop: "end_turn", output: 200, secondsAgo: 5),
        ])
        let stats = try #require(await ClaudeScanner(root: root, limitsFile: noLimits).scan(now: now))
        let usage = try #require(stats.today.first)
        #expect(usage.outputTokens == 500)
        #expect(usage.inputTokens == 20)
        #expect(usage.cacheReadTokens == 2000)
        #expect(usage.cacheWriteTokens == 100)
    }

    @Test func subagentLinesDontChangeTheSessionState() async throws {
        _ = try write("a.jsonl", [
            assistant("m1", stop: "end_turn", output: 1, secondsAgo: 30),
            assistant("s1", stop: "tool_use", output: 1, secondsAgo: 10, sidechain: true),
        ])
        let stats = try #require(await ClaudeScanner(root: root, limitsFile: noLimits).scan(now: now))
        #expect(stats.sessions.first?.state == "waiting")
    }

    /// Claude Code writes subagents to <session>/subagents/: their tokens count for today,
    /// under their own model, and they never show as sessions.
    @Test func subagentTokensCountTowardToday() async throws {
        _ = try write("a.jsonl", [assistant("m1", stop: "end_turn", output: 100, secondsAgo: 30)])
        try FileManager.default.createDirectory(at: project.appendingPathComponent("a/subagents"),
                                                withIntermediateDirectories: true)
        let haiku = assistant("s1", stop: "tool_use", output: 7, secondsAgo: 10, sidechain: true)
            .replacingOccurrences(of: "claude-opus-5-5", with: "claude-haiku-5-5")
        _ = try write("a/subagents/agent-1.jsonl", [haiku])
        let scanner = ClaudeScanner(root: root, limitsFile: noLimits)
        for _ in 1...2 { // a second scan must not count anything twice
            let stats = try #require(await scanner.scan(now: now))
            #expect(stats.sessions.count == 1)
            #expect(stats.today.map(\.model) == ["claude-opus-5-5", "claude-haiku-5-5"])
            #expect(stats.today.map(\.outputTokens) == [100, 7])
        }
    }

    @Test func oldSessionsAreNotListed() async throws {
        _ = try write("a.jsonl", [assistant("m1", stop: "end_turn", output: 1, secondsAgo: 3 * 3600)])
        let stats = try #require(await ClaudeScanner(root: root, limitsFile: noLimits).scan(now: now))
        #expect(stats.sessions.isEmpty)
    }

    @Test func readsOnlyWhatWasAddedAndWaitsForWholeLines() async throws {
        let scanner = ClaudeScanner(root: root, limitsFile: noLimits)
        let url = try write("a.jsonl", [assistant("m1", stop: "end_turn", output: 100, secondsAgo: 60)])
        _ = await scanner.scan(now: now)

        // Claude Code is mid-write: half a line, no newline yet.
        let next = assistant("m2", stop: "tool_use", output: 50, secondsAgo: 5)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(next.prefix(40).utf8))
        var stats = try #require(await scanner.scan(now: now))
        #expect(stats.today.first?.outputTokens == 100)
        #expect(stats.sessions.first?.state == "waiting")

        try handle.write(contentsOf: Data((next.dropFirst(40) + "\n").utf8))
        try handle.close()
        stats = try #require(await scanner.scan(now: now))
        #expect(stats.today.first?.outputTokens == 150)
        #expect(stats.sessions.first?.state == "working")
    }

    @Test func theStartingFolderNamesTheSession() async throws {
        let moved = assistant("m2", stop: "end_turn", output: 1, secondsAgo: 5)
            .replacingOccurrences(of: "/Users/me/Developer/Demo", with: "/Users/me/Developer/Demo/panel")
        _ = try write("a.jsonl", [user(30), moved])
        let stats = try #require(await ClaudeScanner(root: root, limitsFile: noLimits).scan(now: now))
        #expect(stats.sessions.first?.project == "Demo")
    }

    @Test func readsThePlanLimitsSlipwayKeeps() async throws {
        _ = try write("a.jsonl", [assistant("m1", stop: "end_turn", output: 1, secondsAgo: 5)])
        let limits = root.appendingPathComponent("limits.json")
        try #"{"fiveHour":{"resetsAt":"2026-12-01T22:20:00Z","usedPercent":6},"readAt":"2026-12-01T19:59:00Z","week":{"resetsAt":"2026-12-07T12:00:00Z","usedPercent":38.5}}"#
            .write(to: limits, atomically: true, encoding: .utf8)
        let stats = try #require(await ClaudeScanner(root: root, limitsFile: limits).scan(now: now))
        let read = try #require(stats.limits)
        #expect(read.fiveHour == ClaudeLimitWindow(usedPercent: 6, resetsAt: 1_796_163_600_000))
        #expect(read.week?.usedPercent == 38.5)
        #expect(read.readAt == 1_796_155_140_000)
    }

    @Test func noLimitsFileMeansNoLimits() async throws {
        _ = try write("a.jsonl", [assistant("m1", stop: "end_turn", output: 1, secondsAgo: 5)])
        let stats = try #require(await ClaudeScanner(root: root, limitsFile: root.appendingPathComponent("none.json")).scan(now: now))
        #expect(stats.limits == nil)
    }

    @Test func noProjectsFolderMeansNoClaudeField() async {
        let missing = root.appendingPathComponent("nope")
        #expect(await ClaudeScanner(root: missing).scan(now: now) == nil)
    }
}
