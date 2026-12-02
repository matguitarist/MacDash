// Terminal apps MacDash knows, and which one the "terminal" action opens.
// The choice lives in UserDefaults (thread-safe), so the server queue can read
// it while the menu changes it.

import AppKit

nonisolated struct TerminalApp: Identifiable, Hashable, Sendable {
    let bundleID: String
    let name: String
    var id: String { bundleID }
}

nonisolated enum TerminalApps {
    private static let defaultsKey = "terminalBundleID"

    /// In order of preference when nothing is chosen yet: a terminal people
    /// installed on purpose comes before Apple's.
    static let known: [TerminalApp] = [
        TerminalApp(bundleID: "com.mitchellh.ghostty", name: "Ghostty"),
        TerminalApp(bundleID: "com.googlecode.iterm2", name: "iTerm2"),
        TerminalApp(bundleID: "dev.warp.Warp-Stable", name: "Warp"),
        TerminalApp(bundleID: "com.github.wez.wezterm", name: "WezTerm"),
        TerminalApp(bundleID: "net.kovidgoyal.kitty", name: "kitty"),
        TerminalApp(bundleID: "org.alacritty", name: "Alacritty"),
        TerminalApp(bundleID: "com.raphaelamorim.rio", name: "Rio"),
        TerminalApp(bundleID: "co.zeit.hyper", name: "Hyper"),
        TerminalApp(bundleID: "com.apple.Terminal", name: "Terminal"),
    ]

    static var installed: [TerminalApp] {
        known.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }
    }

    /// The chosen terminal if it's still installed, else the first installed one.
    static var preferred: TerminalApp {
        let installed = installed
        if let chosen = UserDefaults.standard.string(forKey: defaultsKey),
           let app = installed.first(where: { $0.bundleID == chosen }) {
            return app
        }
        return installed.first ?? known[known.count - 1]
    }

    static func choose(_ app: TerminalApp) {
        UserDefaults.standard.set(app.bundleID, forKey: defaultsKey)
    }
}
