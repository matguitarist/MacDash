// Loads the action list from
// ~/Library/Application Support/MacDash/actions.json
// and writes a default file on first launch. Edit that file, then choose
// "Reload Actions" in the menu bar to push the new buttons to the phone.

import Foundation

enum ActionKind: String, Codable {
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
}

struct DashAction: Codable, Identifiable {
    let id: String
    let title: String
    /// Icon hint for the phone (see PROTOCOL.md for known names).
    let icon: String
    let kind: ActionKind
    let value: String

    var info: ActionInfo { ActionInfo(id: id, title: title, icon: icon) }
}

final class ActionStore {
    private(set) var actions: [DashAction] = []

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
            actions = try JSONDecoder().decode([DashAction].self, from: data)
            return nil
        } catch {
            actions = Self.defaultActions
            return "actions.json: \(error.localizedDescription)"
        }
    }

    func action(withID id: String) -> DashAction? {
        actions.first { $0.id == id }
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
        DashAction(id: "terminal", title: "Terminal", icon: "terminal", kind: .openApp, value: "com.apple.Terminal"),
        DashAction(id: "activity-monitor", title: "Activity", icon: "monitor", kind: .openApp,
                   value: "com.apple.ActivityMonitor"),
        DashAction(id: "screenshot", title: "Screenshot", icon: "screenshot", kind: .keys, value: "cmd+shift+4"),
        DashAction(id: "mission-control", title: "Mission Ctrl", icon: "windows", kind: .keys, value: "ctrl+up"),
        DashAction(id: "lock", title: "Lock", icon: "lock", kind: .keys, value: "ctrl+cmd+q"),
    ]
}
