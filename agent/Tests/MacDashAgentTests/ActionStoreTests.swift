import AppKit
import Testing
@testable import MacDashAgent

struct ActionStoreTests {
    private let list = [
        DashAction(id: "a", title: "A", icon: "app", kind: .openApp, value: "x"),
        DashAction(id: "b", title: "B", icon: "app", kind: .openApp, value: "y"),
        DashAction(id: "c", title: "C", icon: "app", kind: .openApp, value: "z"),
    ]

    @Test func thePhoneCanReorder() {
        #expect(ActionStore.reordered(list, by: ["c", "a", "b"])?.map(\.id) == ["c", "a", "b"])
    }

    @Test func thePhoneCannotAddDropOrRepeat() {
        #expect(ActionStore.reordered(list, by: ["a", "b"]) == nil)
        #expect(ActionStore.reordered(list, by: ["a", "b", "c", "d"]) == nil)
        #expect(ActionStore.reordered(list, by: ["a", "a", "b"]) == nil)
        #expect(ActionStore.reordered(list, by: ["a", "b", "shell"]) == nil)
    }

    @Test func newIDsAreUnique() {
        #expect(ActionStore.newID(for: "GitHub Page", existing: []) == "github-page")
        #expect(ActionStore.newID(for: "Écran", existing: ["ecran"]) == "ecran-2")
        #expect(ActionStore.newID(for: "", existing: ["action", "action-2"]) == "action-3")
    }

    @Test func recordedKeysReadLikeTheFile() {
        #expect(KeyCombo.combo(keyCode: 12, flags: [.control, .command]) == "ctrl+cmd+q")
        #expect(KeyCombo.combo(keyCode: 105, flags: []) == "f13")
        #expect(KeyCombo.combo(keyCode: 36, flags: []) == "return")
        #expect(KeyCombo.combo(keyCode: 999, flags: []) == nil)
    }

    @Test func combosAreCheckedAndShownAsSymbols() {
        #expect(KeyCombo.isValid("cmd+shift+4"))
        #expect(KeyCombo.isValid("f13"))
        #expect(!KeyCombo.isValid("cmd+shift"))
        #expect(!KeyCombo.isValid("cmd+banana"))
        #expect(KeyCombo.symbols("cmd+ctrl+q") == "⌃⌘Q")
        #expect(KeyCombo.symbols("ctrl+up") == "⌃↑")
    }
}
