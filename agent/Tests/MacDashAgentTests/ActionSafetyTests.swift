import Foundation
import Testing
@testable import MacDashAgent

struct ActionSafetyTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("macdash-actions-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A typo in actions.json, then a button moved on the phone: the file was replaced by the
    /// default buttons and everything in it was lost.
    @Test func anUnreadableFileIsKeptBeforeItIsReplaced() throws {
        let url = try folder().appendingPathComponent("actions.json")
        let broken = #"[{"id":"mine","title":"My button",}"#
        try broken.write(to: url, atomically: true, encoding: .utf8)
        let store = ActionStore(url: url)
        #expect(store.reload() != nil)
        let ids = store.actions.map(\.id)
        #expect(store.reorder(Array(ids.reversed())) != nil)
        #expect(try String(contentsOf: store.unreadableCopyURL, encoding: .utf8) == broken)
        #expect(store.reload() == nil)
        #expect(store.actions.map(\.id) == ids.reversed())
    }

    @Test func aTypoDoesNotReplaceTheButtonsInUse() throws {
        let url = try folder().appendingPathComponent("actions.json")
        let store = ActionStore(url: url)
        let mine = DashAction(id: "mine", title: "Mine", icon: "app", kind: .openURL, value: "https://example.com")
        #expect(store.save([mine]) == nil)
        try "[".write(to: url, atomically: true, encoding: .utf8)
        #expect(store.reload() != nil)
        #expect(store.actions == [mine])
    }

    /// 200 KB on stderr filled the pipe, and the command never ended.
    @Test(.timeLimit(.minutes(1))) func aCommandThatFillsStderrStillEnds() async {
        let outcome = await withCheckedContinuation { continuation in
            ActionRunner().runProcess("/bin/zsh", arguments: ["-c", "head -c 200000 /dev/zero | tr '\\0' x >&2; echo oops >&2; exit 3"]) {
                continuation.resume(returning: $0)
            }
        }
        #expect(!outcome.ok)
        #expect(outcome.message?.hasSuffix("oops") == true)
        #expect((outcome.message?.count ?? .max) <= 4096)
    }
}
