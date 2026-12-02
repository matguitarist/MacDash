// Loads the action list from
// ~/Library/Application Support/MacDash/actions.json
// and writes a default file on first launch. The Actions window edits it, and the
// phone can reorder it; either way every connected phone gets the new buttons.

import Foundation
import os

nonisolated enum ActionKind: String, Codable, Sendable, CaseIterable {
    /// value = bundle ID ("com.apple.Terminal") or an absolute .app path
    case openApp
    /// value = any URL ("https://…", "obsidian://…")
    case openURL
    /// value = Shortcuts.app shortcut name
    case shortcut
    /// value = key combo, e.g. "cmd+shift+4" (needs Accessibility permission)
    case keys
    /// value = playPause | next | previous | volumeUp | volumeDown | mute
    case media
    /// value = command run with /bin/zsh -lc (stays on the Mac, never sent by the phone)
    case shell
    /// value ignored: opens the terminal chosen in the menu (Ghostty, Terminal, iTerm2…)
    case terminal
}

nonisolated struct DashAction: Codable, Identifiable, Sendable, Hashable {
    /// Stable: the phone sends it to run the action. Never changes after creation.
    let id: String
    var title: String
    /// Icon hint for the phone (see PROTOCOL.md for known names).
    var icon: String
    var kind: ActionKind
    var value: String

    var info: ActionInfo { ActionInfo(id: id, title: title, icon: icon) }
}

/// Read by the server's queue, reloaded from the menu bar: the list sits behind a lock.
nonisolated final class ActionStore: Sendable {
    private let state = OSAllocatedUnfairLock<[DashAction]>(initialState: [])

    var actions: [DashAction] { state.withLock { $0 } }

    static var configURL: URL {
        let supportDirectory = FileManager.default.urls(for: .applicationSupportDirectory,
                                                        in: .userDomainMask)[0]
        return supportDirectory.appendingPathComponent("MacDash/actions.json")
    }

    /// Returns an error description if the file couldn't be read; defaults are used instead.
    @discardableResult
    func reload() -> String? {
        let url = Self.configURL
        if !FileManager.default.fileExists(atPath: url.path) {
            writeDefaults(to: url)
        }
        do {
            let data = try Data(contentsOf: url)
            let decoded = try JSONDecoder().decode([DashAction].self, from: data)
            state.withLock { $0 = decoded }
            return nil
        } catch {
            state.withLock { $0 = Self.defaultActions }
            return "actions.json: \(error.localizedDescription)"
        }
    }

    func action(withID id: String) -> DashAction? {
        state.withLock { actions in actions.first { $0.id == id } }
    }

    /// Writes the list and makes it current. Returns an error description if it couldn't be written.
    @discardableResult
    func save(_ actions: [DashAction]) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            let data = try encoder.encode(actions)
            let url = Self.configURL
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            state.withLock { $0 = actions }
            return nil
        } catch {
            return "actions.json: \(error.localizedDescription)"
        }
    }

    /// The new order, or nil when `ids` isn't exactly the current IDs rearranged:
    /// the phone may reorder buttons, never add, drop or change one.
    static func reordered(_ actions: [DashAction], by ids: [String]) -> [DashAction]? {
        let current = actions.map(\.id)
        guard ids.count == current.count, Set(ids) == Set(current), Set(ids).count == ids.count else { return nil }
        let byID = Dictionary(actions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[$0] }
    }

    /// Saves the order the phone sent. Returns the new list, or nil if it was refused.
    func reorder(_ ids: [String]) -> [DashAction]? {
        guard let list = Self.reordered(actions, by: ids), save(list) == nil else { return nil }
        return list
    }

    /// "github", "github-2"…: from the title, unique among `existing`.
    static func newID(for title: String, existing: Set<String>) -> String {
        let words = title.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
        let base = words.isEmpty ? "action" : words.joined(separator: "-")
        var id = base
        var number = 2
        while existing.contains(id) {
            id = "\(base)-\(number)"
            number += 1
        }
        return id
    }

    private func writeDefaults(to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(Self.defaultActions) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    static let defaultActions: [DashAction] = [
        DashAction(id: "play-pause", title: "Play/Pause", icon: "play", kind: .media, value: "playPause"),
        DashAction(id: "previous", title: "Previous", icon: "previous", kind: .media, value: "previous"),
        DashAction(id: "next", title: "Next", icon: "next", kind: .media, value: "next"),
        DashAction(id: "volume-down", title: "Vol −", icon: "volumeDown", kind: .media, value: "volumeDown"),
        DashAction(id: "volume-up", title: "Vol +", icon: "volumeUp", kind: .media, value: "volumeUp"),
        DashAction(id: "mute", title: "Mute", icon: "mute", kind: .media, value: "mute"),
        DashAction(id: "terminal", title: "Terminal", icon: "terminal", kind: .terminal, value: ""),
        DashAction(id: "activity-monitor", title: "Activity", icon: "monitor", kind: .openApp,
                   value: "com.apple.ActivityMonitor"),
        // F13: the Print Screen key, which Vorssaint's screenshot tool uses.
        DashAction(id: "screenshot", title: "Screenshot", icon: "screenshot", kind: .keys, value: "f13"),
        DashAction(id: "mission-control", title: "Mission Ctrl", icon: "windows", kind: .keys, value: "ctrl+up"),
        DashAction(id: "lock", title: "Lock", icon: "lock", kind: .keys, value: "ctrl+cmd+q"),
    ]
}
