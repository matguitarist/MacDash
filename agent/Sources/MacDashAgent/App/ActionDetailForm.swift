// One action's settings in the Actions window.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ActionDetailForm: View {
    @Binding var action: DashAction
    @ObservedObject var controller: AgentController
    @State private var shortcuts: [String] = []
    @State private var running = false
    @State private var outcome: ActionOutcome?

    var body: some View {
        Form {
            Section {
                TextField("Title", text: $action.title, prompt: Text("Shown under the button"))
                Picker("Icon", selection: $action.icon) {
                    ForEach(ActionIcon.all) { icon in
                        Label(icon.name, systemImage: icon.symbol).tag(icon.hint)
                    }
                    // A hint written by hand in actions.json stays selectable.
                    if !ActionIcon.all.contains(where: { $0.hint == action.icon }) {
                        Text(verbatim: action.icon).tag(action.icon)
                    }
                }
            }

            Section {
                Picker("Does", selection: kind) {
                    ForEach(ActionKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                valueField
            } footer: {
                Text(action.kind.footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent {
                    Button("Run on This Mac") { run() }
                        .disabled(running)
                        .help("Try the button here, the way the phone runs it")
                } label: {
                    if let outcome {
                        if outcome.ok {
                            Label("Done", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            Label(outcome.message ?? String(localized: "Failed"), systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task(id: action.kind) {
            if action.kind == .shortcut { shortcuts = await ShortcutsList.load() }
        }
    }

    /// A new kind starts with its own value, and its own icon unless one was picked.
    private var kind: Binding<ActionKind> {
        Binding {
            action.kind
        } set: { newKind in
            guard newKind != action.kind else { return }
            if action.icon == action.kind.defaultIcon { action.icon = newKind.defaultIcon }
            action.value = newKind == .media ? MediaKey.all[0].value : ""
            action.kind = newKind
            outcome = nil
        }
    }

    @ViewBuilder
    private var valueField: some View {
        switch action.kind {
        case .openApp:
            AppField(value: $action.value)
        case .openURL:
            TextField("Link", text: $action.value, prompt: Text(verbatim: "https://…"))
        case .shortcut:
            if shortcuts.isEmpty {
                TextField("Shortcut", text: $action.value, prompt: Text("Name in the Shortcuts app"))
            } else {
                Picker("Shortcut", selection: $action.value) {
                    if !shortcuts.contains(action.value) {
                        Text(action.value.isEmpty ? String(localized: "Choose a Shortcut") : action.value)
                            .tag(action.value)
                    }
                    ForEach(shortcuts, id: \.self) { Text(verbatim: $0).tag($0) }
                }
            }
        case .keys:
            KeyComboField(combo: $action.value)
        case .media:
            Picker("Key", selection: $action.value) {
                ForEach(MediaKey.all) { Text($0.name).tag($0.value) }
            }
        case .shell:
            TextField("Command", text: $action.value, prompt: Text(verbatim: "pmset displaysleepnow"), axis: .vertical)
                .font(.body.monospaced())
                .lineLimit(1...4)
        case .terminal:
            LabeledContent("Opens") { Text(verbatim: controller.terminal.name) }
        }
    }

    private func run() {
        running = true
        outcome = nil
        let action = action
        Task {
            outcome = await controller.runHere(action)
            running = false
        }
    }
}

extension ActionKind {
    var label: String {
        switch self {
        case .openApp: String(localized: "Open an App")
        case .openURL: String(localized: "Open a Link")
        case .shortcut: String(localized: "Run a Shortcut")
        case .keys: String(localized: "Press Keys")
        case .media: String(localized: "Media Key")
        case .shell: String(localized: "Run a Command")
        case .terminal: String(localized: "Open the Terminal")
        }
    }

    var footer: String {
        switch self {
        case .openApp: String(localized: "Opens the app, or brings it forward if it's already open.")
        case .openURL: String(localized: "Any link, including app links such as obsidian://.")
        case .shortcut: String(localized: "Runs a shortcut from the Shortcuts app.")
        case .keys: String(localized: "Presses the keys on this Mac. Needs Accessibility permission.")
        case .media: String(localized: "Same as the media keys on a Mac keyboard. Needs Accessibility permission.")
        case .shell: String(localized: "Runs with zsh on this Mac. The phone only sends which button was tapped, never the command.")
        case .terminal: String(localized: "Opens the terminal chosen in the MacDash menu.")
        }
    }

    var defaultIcon: String {
        switch self {
        case .openApp, .shortcut: "app"
        case .openURL: "web"
        case .keys: "tap"
        case .media: "play"
        case .shell, .terminal: "terminal"
        }
    }
}

struct MediaKey: Identifiable {
    let value: String
    let name: String
    var id: String { value }

    static let all: [MediaKey] = [
        MediaKey(value: "playPause", name: String(localized: "Play/Pause")),
        MediaKey(value: "previous", name: String(localized: "Previous")),
        MediaKey(value: "next", name: String(localized: "Next")),
        MediaKey(value: "volumeDown", name: String(localized: "Volume Down")),
        MediaKey(value: "volumeUp", name: String(localized: "Volume Up")),
        MediaKey(value: "mute", name: String(localized: "Mute")),
    ]
}

// MARK: - App

/// Stores the bundle ID of the app chosen, or its path when it has none.
private struct AppField: View {
    @Binding var value: String

    var body: some View {
        LabeledContent("App") {
            HStack(spacing: Space.sm) {
                if let url = appURL {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable()
                        .frame(width: Space.lg, height: Space.lg)
                    Text(verbatim: url.deletingPathExtension().lastPathComponent)
                } else if !value.isEmpty {
                    Label("Not found", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .help(value)
                }
                Button("Choose…") { choose() }
            }
        }
    }

    private var appURL: URL? {
        guard !value.isEmpty else { return nil }
        if value.hasPrefix("/") {
            return FileManager.default.fileExists(atPath: value) ? URL(fileURLWithPath: value) : nil
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: value)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = String(localized: "Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        value = Bundle(url: url)?.bundleIdentifier ?? url.path
    }
}

// MARK: - Keys

/// The combo as text ("ctrl+cmd+q"), with a recorder that fills it from the next key press.
private struct KeyComboField: View {
    @Binding var combo: String
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        TextField("Keys", text: $combo, prompt: Text(verbatim: "cmd+shift+4"))
        LabeledContent {
            Button(recording ? String(localized: "Press the Keys…") : String(localized: "Record Keys")) {
                recording ? stop() : start()
            }
            .help("Press the keys to send, or Escape to cancel")
        } label: {
            if !combo.isEmpty, !KeyCombo.isValid(combo) {
                Label("Unknown key", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            } else {
                Text(verbatim: KeyCombo.symbols(combo)).font(.title3.monospaced())
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                // Escape with no modifier cancels; Escape is still reachable as text.
                if event.keyCode == 53, flags.isEmpty {
                    stop()
                } else if let recorded = KeyCombo.combo(keyCode: event.keyCode, flags: flags) {
                    combo = recorded
                    stop()
                }
            }
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

nonisolated enum KeyCombo {
    /// The name each key code is written with, preferring the short common one.
    private static let names: [CGKeyCode: String] = {
        var names: [CGKeyCode: String] = [:]
        let aliases: Set<String> = ["enter", "backspace", "esc", "printscreen"]
        for (name, code) in KeyCodes.map where !aliases.contains(name) { names[code] = name }
        return names
    }()

    static func combo(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> String? {
        guard let key = names[CGKeyCode(keyCode)] else { return nil }
        var parts: [String] = []
        if flags.contains(.control) { parts.append("ctrl") }
        if flags.contains(.option) { parts.append("opt") }
        if flags.contains(.shift) { parts.append("shift") }
        if flags.contains(.command) { parts.append("cmd") }
        return (parts + [key]).joined(separator: "+")
    }

    private static let modifiers: [String: String] = [
        "ctrl": "⌃", "control": "⌃", "alt": "⌥", "opt": "⌥", "option": "⌥",
        "shift": "⇧", "cmd": "⌘", "command": "⌘", "fn": "fn ",
    ]
    private static let keySymbols: [String: String] = [
        "left": "←", "right": "→", "up": "↑", "down": "↓", "return": "↩", "enter": "↩", "tab": "⇥",
        "space": "Space", "delete": "⌫", "backspace": "⌫", "escape": "⎋", "esc": "⎋",
    ]

    private static func parts(_ combo: String) -> [String] {
        combo.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// One key and any modifiers, as ActionRunner reads them.
    static func isValid(_ combo: String) -> Bool {
        let keys = parts(combo).filter { modifiers[$0] == nil }
        return keys.count == 1 && KeyCodes.map[keys[0]] != nil
    }

    /// "ctrl+cmd+q" → "⌃⌘Q", in the order macOS menus show modifiers.
    static func symbols(_ combo: String) -> String {
        let list = parts(combo)
        let order = ["⌃", "⌥", "⇧", "⌘", "fn "]
        let mods = list.compactMap { modifiers[$0] }.sorted { order.firstIndex(of: $0)! < order.firstIndex(of: $1)! }
        let keys = list.filter { modifiers[$0] == nil }.map { keySymbols[$0] ?? $0.uppercased() }
        return (mods + keys).joined()
    }
}

// MARK: - Shortcuts

nonisolated enum ShortcutsList {
    /// Names from `shortcuts list`, or none if it fails.
    static func load() async -> [String] {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice
            do { try process.run() } catch { return [] }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return [] }
            return String(decoding: data, as: UTF8.self)
                .split(separator: "\n").map(String.init)
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }.value
    }
}
