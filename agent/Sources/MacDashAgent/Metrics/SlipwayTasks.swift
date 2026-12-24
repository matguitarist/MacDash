// The owner's tasks in Slipway, read with its command line tool: what they put on
// Now, what waits for their review, and the Inbox. The phone can complete a task it
// was shown on Now or in the Inbox, and reopen one it completed a moment ago; nothing else.

import AppKit
import Foundation
import os
import ProcessKit

nonisolated final class TasksBox: Sendable {
    private let state = OSAllocatedUnfairLock<TasksStats?>(initialState: nil)
    var value: TasksStats? { state.withLock { $0 } }
    func set(_ value: TasksStats?) { state.withLock { $0 = value } }
}

/// Runs a command line tool and keeps its output, or says in a few words why it couldn't.
nonisolated enum Tool {
    struct Failure: Error, Equatable {
        let message: String
    }

    static func run(_ path: String, _ arguments: [String], timeout: Duration = .seconds(10),
                    name: String) async -> Result<Data, Failure> {
        do {
            let output = try await Shell.run(path, arguments, options: Shell.Options(timeout: timeout))
            guard output.succeeded else {
                return .failure(Failure(message: message(stdout: output.stdout, fallback: output.message)
                                        ?? "\(name) failed (\(output.status))"))
            }
            return .success(output.stdout)
        } catch ShellError.timedOut {
            return .failure(Failure(message: "\(name) didn't answer"))
        } catch {
            return .failure(Failure(message: error.localizedDescription))
        }
    }

    /// The sentence in `{"error":{"code":"locked","message":"…"},"ok":false}`, else the tool's last words.
    static func message(stdout: Data, fallback: String) -> String? {
        struct Answer: Decodable {
            struct Problem: Decodable { let message: String }
            let error: Problem
        }
        if let answer = try? JSONDecoder().decode(Answer.self, from: stdout) { return answer.error.message }
        let text = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

nonisolated enum SlipwayCLI {
    /// Where Slipway installs its command, then Homebrew's places.
    static let candidates = ["~/.local/bin/slipway", "/opt/homebrew/bin/slipway", "/usr/local/bin/slipway"]
    static let bundleID = "com.slipway.app"
    static let listLimit = 30

    static var path: String? {
        candidates.map { ($0 as NSString).expandingTildeInPath }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// The command opens Slipway when it's closed. Reading the lists must not: quitting it would never last.
    static var isOpen: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    private struct ListFile: Decodable {
        let tasks: [TaskItem]
        let total: Int?
    }

    /// `{"tasks":[…],"total":n}`; extra task fields are ignored.
    static func decodeList(_ data: Data) -> (tasks: [TaskItem], total: Int)? {
        guard let file = try? JSONDecoder().decode(ListFile.self, from: data) else { return nil }
        return (file.tasks, file.total ?? file.tasks.count)
    }

    /// Now, In Review and the Inbox, or why they couldn't be read.
    static func readLists() async -> TasksStats {
        guard let path else { return .failed("Slipway isn't installed") }
        guard isOpen else { return .failed("Slipway isn't open") }
        async let now = list(path, ["--horizon", "now"])
        async let review = list(path, ["--status", "in-review"])
        async let inbox = list(path, ["--inbox"])
        do {
            let (now, review, inbox) = try await (now.get(), review.get(), inbox.get())
            return TasksStats(today: now.tasks, inbox: inbox.tasks, review: review.tasks,
                              todayTotal: now.total, inboxTotal: inbox.total, reviewTotal: review.total,
                              problem: nil)
        } catch {
            return .failed(error.message)
        }
    }

    private static func list(_ path: String, _ filter: [String]) async
        -> Result<(tasks: [TaskItem], total: Int), Tool.Failure> {
        let arguments = ["tasks", "list"] + filter + ["--limit", "\(listLimit)", "--json"]
        return await Tool.run(path, arguments, name: "Slipway").flatMap { data in
            decodeList(data).map { .success($0) }
                ?? .failure(Tool.Failure(message: "Slipway answered in a way MacDash doesn't read"))
        }
    }

    static func complete(_ id: String) async -> ActionOutcome { await change(["tasks", "complete", id, "--json"]) }
    static func reopen(_ id: String) async -> ActionOutcome { await change(["tasks", "reopen", id, "--json"]) }

    private static func change(_ arguments: [String]) async -> ActionOutcome {
        guard let path else { return .failure("Slipway isn't installed") }
        switch await Tool.run(path, arguments, name: "Slipway") {
        case .success: return .success
        case .failure(let error): return .failure(error.message)
        }
    }
}

/// Reads the lists every 20 s while a panel is connected, every 5 min while nobody is at the Mac.
final class TasksMonitor {
    private nonisolated static let interval: TimeInterval = 20
    private nonisolated static let awayInterval: TimeInterval = 300
    private let box: TasksBox
    private var task: Task<Void, Never>?

    init(box: TasksBox) {
        self.box = box
    }

    func start() {
        guard task == nil else { return }
        let box = box
        task = Task.detached(priority: .utility) {
            var lastRead = Date.distantPast
            while !Task.isCancelled {
                let age = Date().timeIntervalSince(lastRead)
                if age >= Self.awayInterval || !PresenceSampler.sample().isAway {
                    let lists = await SlipwayCLI.readLists()
                    guard !Task.isCancelled else { return }
                    box.set(lists)
                    lastRead = Date()
                }
                try? await Task.sleep(for: .seconds(Self.interval))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        box.set(nil)
    }
}
