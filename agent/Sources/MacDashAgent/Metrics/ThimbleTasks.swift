// The owner's Today and Inbox in Thimble, read with its command line tool
// (`thimble tasks list --today --json`). The phone can complete a task it was
// shown, and reopen one it completed a moment ago; nothing else.

import Foundation
import os

nonisolated final class TasksBox: Sendable {
    private let state = OSAllocatedUnfairLock<TasksStats?>(initialState: nil)
    var value: TasksStats? { state.withLock { $0 } }
    func set(_ value: TasksStats?) { state.withLock { $0 = value } }
}

nonisolated enum ThimbleCLI {
    /// Where Thimble installs its command, then Homebrew's places.
    static let candidates = ["~/.local/bin/thimble", "/opt/homebrew/bin/thimble", "/usr/local/bin/thimble"]
    static let listLimit = 30

    static var path: String? {
        candidates.map { ($0 as NSString).expandingTildeInPath }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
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

    /// Today and the Inbox, or why they couldn't be read.
    static func readLists() -> TasksStats {
        guard let path else { return .failed("Thimble isn't installed") }
        let today = run(path, ["tasks", "list", "--today", "--limit", "\(listLimit)", "--json"])
        let inbox = run(path, ["tasks", "list", "--inbox", "--limit", "\(listLimit)", "--json"])
        switch (today, inbox) {
        case (.success(let todayData), .success(let inboxData)):
            guard let today = decodeList(todayData), let inbox = decodeList(inboxData) else {
                return .failed("Thimble answered in a way MacDash doesn't read")
            }
            return TasksStats(today: today.tasks, inbox: inbox.tasks, todayTotal: today.total,
                              inboxTotal: inbox.total, problem: nil)
        case (.failure(let error), _), (_, .failure(let error)):
            return .failed(error.message)
        }
    }

    static func complete(_ id: String) -> ActionOutcome { change(["tasks", "complete", id, "--json"]) }
    static func reopen(_ id: String) -> ActionOutcome { change(["tasks", "reopen", id, "--json"]) }

    private static func change(_ arguments: [String]) -> ActionOutcome {
        guard let path else { return .failure("Thimble isn't installed") }
        switch run(path, arguments) {
        case .success: return .success
        case .failure(let error): return .failure(error.message)
        }
    }

    struct Failure: Error {
        let message: String
    }

    /// Collects a pipe's bytes on another thread, so a full pipe can't stall the tool.
    private final class Sink: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func append(_ chunk: Data) { lock.withLock { data.append(chunk) } }
        var value: Data { lock.withLock { data } }
    }

    /// Runs the tool with no shell in between (the id is one argument, never parsed).
    static func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 10) -> Result<Data, Failure> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        let out = Sink(), err = Sink()
        let reading = DispatchGroup()
        for (pipe, sink) in [(output, out), (errors, err)] {
            reading.enter()
            DispatchQueue.global(qos: .utility).async {
                sink.append(pipe.fileHandleForReading.readDataToEndOfFile())
                reading.leave()
            }
        }
        do {
            try process.run()
        } catch {
            return .failure(Failure(message: error.localizedDescription))
        }
        if reading.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            return .failure(Failure(message: "Thimble didn't answer"))
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let text = String(decoding: err.value.isEmpty ? out.value : err.value, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(Failure(message: text.isEmpty ? "Thimble failed (\(process.terminationStatus))" : text))
        }
        return .success(out.value)
    }
}

/// Reads the lists every 20 s while a panel is connected.
final class TasksMonitor {
    private static let interval: Duration = .seconds(20)
    private let box: TasksBox
    private var task: Task<Void, Never>?

    init(box: TasksBox) {
        self.box = box
    }

    func start() {
        guard task == nil else { return }
        let box = box
        task = Task.detached(priority: .utility) {
            while !Task.isCancelled {
                box.set(ThimbleCLI.readLists())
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
