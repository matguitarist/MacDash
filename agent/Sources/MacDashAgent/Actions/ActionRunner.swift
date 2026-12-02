// Executes a DashAction on the Mac. Keyboard and media actions post
// CGEvents, which requires Accessibility permission for this app
// (System Settings → Privacy & Security → Accessibility).

import AppKit
import ApplicationServices

nonisolated struct ActionOutcome: Sendable {
    let ok: Bool
    let message: String?

    static let success = ActionOutcome(ok: true, message: nil)
    static func failure(_ message: String) -> ActionOutcome { ActionOutcome(ok: false, message: message) }
}

nonisolated final class ActionRunner {
    func run(_ action: DashAction, completion: @escaping @Sendable (ActionOutcome) -> Void) {
        switch action.kind {
        case .openApp:
            openApp(action.value, completion: completion)
        case .terminal:
            openApp(TerminalApps.preferred.bundleID, completion: completion)
        case .openURL:
            guard let url = URL(string: action.value) else {
                return completion(.failure("Invalid URL: \(action.value)"))
            }
            completion(NSWorkspace.shared.open(url) ? .success : .failure("Couldn't open \(action.value)"))
        case .shortcut:
            runProcess("/usr/bin/shortcuts", arguments: ["run", action.value], completion: completion)
        case .shell:
            runProcess("/bin/zsh", arguments: ["-lc", action.value], completion: completion)
        case .keys:
            completion(postKeyCombo(action.value))
        case .media:
            completion(postMediaKey(action.value))
        }
    }

    // MARK: - Apps

    private func openApp(_ identifier: String, completion: @escaping @Sendable (ActionOutcome) -> Void) {
        let appURL: URL?
        if identifier.hasPrefix("/") {
            appURL = URL(fileURLWithPath: identifier)
        } else {
            appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
        }
        guard let appURL else { return completion(.failure("App not found: \(identifier)")) }

        NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error {
                completion(.failure(error.localizedDescription))
            } else {
                completion(.success)
            }
        }
    }

    // MARK: - Processes

    private func runProcess(_ path: String, arguments: [String], completion: @escaping @Sendable (ActionOutcome) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = FileHandle.nullDevice
        process.terminationHandler = { finished in
            if finished.terminationStatus == 0 {
                completion(.success)
            } else {
                let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
                let errorText = String(data: errorData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                completion(.failure(errorText?.isEmpty == false ? errorText! : "Exit code \(Int(finished.terminationStatus))"))
            }
        }
        do {
            try process.run()
        } catch {
            completion(.failure(error.localizedDescription))
        }
    }

    // MARK: - Keyboard

    private func postKeyCombo(_ combo: String) -> ActionOutcome {
        guard AXIsProcessTrusted() else { return .failure("Accessibility permission needed") }

        guard let (keyCode, flags) = KeyCodes.event(for: combo) else { return .failure("Unknown key in \"\(combo)\"") }

        let source = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        keyDown?.flags = flags
        keyUp?.flags = flags
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
        return .success
    }

    // MARK: - Media keys

    /// NX_KEYTYPE_* values from IOKit/hidsystem/ev_keymap.h.
    private static let mediaKeyTypes: [String: Int] = [
        "volumeUp": 0,      // NX_KEYTYPE_SOUND_UP
        "volumeDown": 1,    // NX_KEYTYPE_SOUND_DOWN
        "mute": 7,          // NX_KEYTYPE_MUTE
        "playPause": 16,    // NX_KEYTYPE_PLAY
        "next": 17,         // NX_KEYTYPE_NEXT
        "previous": 18,     // NX_KEYTYPE_PREVIOUS
    ]

    private func postMediaKey(_ name: String) -> ActionOutcome {
        guard AXIsProcessTrusted() else { return .failure("Accessibility permission needed") }
        guard let keyType = Self.mediaKeyTypes[name] else { return .failure("Unknown media key: \(name)") }

        // Media keys are "system defined" events (subtype 8), not normal key events.
        for isDown in [true, false] {
            let state = isDown ? 0xA : 0xB
            let event = NSEvent.otherEvent(with: .systemDefined,
                                           location: .zero,
                                           modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                                           timestamp: 0,
                                           windowNumber: 0,
                                           context: nil,
                                           subtype: 8,
                                           data1: (keyType << 16) | (state << 8),
                                           data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
        return .success
    }
}

/// US-ANSI virtual key codes (Carbon kVK_* values).
nonisolated enum KeyCodes {
    static let map: [String: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26,
        "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
        "return": 36, "enter": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42,
        ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50,
        "delete": 51, "backspace": 51, "escape": 53, "esc": 53,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97,
        "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
        // F13 is Print Screen on PC keyboards; screenshot apps such as Vorssaint bind it.
        "f13": 105, "f14": 107, "f15": 113, "f16": 106, "f17": 64, "f18": 79, "f19": 80, "f20": 90,
        "printscreen": 105,
        "left": 123, "right": 124, "down": 125, "up": 126,
    ]

    /// The key code and flags a real keyboard would send for "ctrl+up", "f13"…;
    /// nil when the combo names no known key.
    static func event(for combo: String) -> (keyCode: CGKeyCode, flags: CGEventFlags)? {
        var flags: CGEventFlags = []
        var keyCode: CGKeyCode?
        for part in combo.lowercased().split(separator: "+").map({ String($0).trimmingCharacters(in: .whitespaces) }) {
            switch part {
            case "cmd", "command": flags.insert(.maskCommand)
            case "shift": flags.insert(.maskShift)
            case "alt", "opt", "option": flags.insert(.maskAlternate)
            case "ctrl", "control": flags.insert(.maskControl)
            case "fn": flags.insert(.maskSecondaryFn)
            default: keyCode = map[part]
            }
        }
        guard let keyCode else { return nil }
        // A real keyboard flags F-keys as function keys; hotkey apps (Vorssaint's
        // F13 screenshot) can ignore a synthetic F-key without that flag.
        if functionKeys.contains(keyCode) { flags.insert(.maskSecondaryFn) }
        // A real arrow key carries Fn and Numeric Pad. macOS stores Mission Control
        // (and other arrow shortcuts) with Fn, so without it Control-Up reaches the
        // front app as a plain Up instead.
        if arrowKeys.contains(keyCode) { flags.formUnion([.maskSecondaryFn, .maskNumericPad]) }
        return (keyCode, flags)
    }

    /// Left, right, down, up.
    static let arrowKeys: Set<CGKeyCode> = [123, 124, 125, 126]

    /// F1–F20 key codes.
    static let functionKeys: Set<CGKeyCode> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]
}
