// Brings forward the terminal tab a Claude Code session runs in. Claude Code
// puts the session's title in the terminal's title ("✳ New page ideas"), so the
// tab is found by its title through Accessibility: each window's own title, then
// the tab buttons of windows with native tabs (Ghostty, Terminal).

import AppKit
import ApplicationServices

enum SessionFocus {
    static func focus(title: String) -> ActionOutcome {
        guard AXIsProcessTrusted() else { return .failure("Accessibility permission needed") }
        let preferred = TerminalApps.preferred.bundleID
        let known = Set(TerminalApps.known.map(\.bundleID))
        // The chosen terminal first, then any other open terminal or Antigravity IDE.
        let apps = NSWorkspace.shared.runningApplications
            .filter { app in
                let bundle = app.bundleIdentifier ?? ""
                if known.contains(bundle) { return true }
                if let name = app.localizedName, name.localizedCaseInsensitiveContains("Antigravity") { return true }
                return bundle.localizedCaseInsensitiveContains("antigravity")
            }
            .sorted { $0.bundleIdentifier == preferred && $1.bundleIdentifier != preferred }

        for app in apps {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            let windows = children(of: element, attribute: kAXWindowsAttribute)
            // Tab buttons first: macOS lists a background tab as a window of its
            // own too, and raising that window doesn't select its tab.
            for window in windows {
                for tab in tabs(in: window) where matches(text(tab, kAXTitleAttribute), session: title) {
                    AXUIElementPerformAction(tab, kAXPressAction as CFString)
                    // Each tab is a window of its own, and `window` is the tab that was
                    // showing: raising it would switch back. Raise the session's own.
                    let shown = children(of: element, attribute: kAXWindowsAttribute)
                        .first { matches(text($0, kAXTitleAttribute), session: title) }
                    bringForward(shown ?? window, of: app, appElement: element)
                    return .success
                }
            }
            for window in windows where matches(text(window, kAXTitleAttribute), session: title) {
                bringForward(window, of: app, appElement: element)
                return .success
            }
        }
        // No tab shows it (a window on another Space, or an untitled session):
        // the terminal still comes forward, which is where the session is.
        if let app = apps.first {
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(app.processIdentifier),
                                         kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        }
        return .failure("No terminal tab shows this session")
    }

    /// A tab's title holds the session's title after a status mark ("◐ ", "✳ ").
    nonisolated static func matches(_ candidate: String?, session title: String) -> Bool {
        let title = title.trimmingCharacters(in: .whitespaces)
        guard let candidate, !title.isEmpty, title != "Untitled session" else { return false }
        return candidate.localizedCaseInsensitiveContains(title)
    }

    private static func bringForward(_ window: AXUIElement, of app: NSRunningApplication, appElement: AXUIElement) {
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        // The agent is a background app, which macOS doesn't let activate others
        // politely; through Accessibility it can.
        AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    private static func tabs(in window: AXUIElement) -> [AXUIElement] {
        children(of: window, attribute: kAXChildrenAttribute)
            .filter { text($0, kAXRoleAttribute) == kAXTabGroupRole }
            .flatMap { children(of: $0, attribute: kAXChildrenAttribute) }
            .filter { text($0, kAXRoleAttribute) == kAXRadioButtonRole }
    }

    private static func children(of element: AXUIElement, attribute: String) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private static func text(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
