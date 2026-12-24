// MacDash lives in the menu bar. While one of its windows is open it is a normal app, with a
// Dock icon and menus (macOS gives neither to a background app), then it goes back.

import AppKit

final class DockPresence: NSObject {
    static let shared = DockPresence()

    func start() {
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.willCloseNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowsChanged), name: name, object: nil)
        }
        update()
    }

    /// Call before opening a window from the menu bar, so its menus are there from the start.
    func willOpenWindow() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    @objc private func windowsChanged(_ note: Notification) {
        // willClose comes while the window is still visible.
        DispatchQueue.main.async { self.update() }
    }

    private func update() {
        let policy: NSApplication.ActivationPolicy = NSApp.windows.contains(where: Self.counts) ? .regular : .accessory
        guard NSApp.activationPolicy() != policy else { return }
        NSApp.setActivationPolicy(policy)
        if policy == .regular { NSApp.activate() }
    }

    /// Settings, Actions, Help, About and Sparkle's windows; not the panel under the menu bar icon.
    static func counts(_ window: NSWindow) -> Bool {
        (window.isVisible || window.isMiniaturized) && window.level == .normal && window.styleMask.contains(.titled)
    }
}
