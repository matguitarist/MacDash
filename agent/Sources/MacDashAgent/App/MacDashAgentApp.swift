// Menu bar entry point. No Dock icon, no main window.

import AppKit
import SwiftUI

@main
struct MacDashAgentApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var controller = AgentController.shared

    var body: some Scene {
        MenuBarExtra("MacDash", systemImage: "gauge.with.dots.needle.33percent") {
            MenuContentView(controller: controller)
        }
        .menuBarExtraStyle(.window)

        Window(String(localized: "Actions"), id: ActionsEditor.windowID) {
            ActionsEditor(controller: controller)
        }
        .defaultSize(width: 720, height: 480)
        .windowResizability(.contentMinSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched with `swift run` (no Info.plist LSUIElement).
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in AgentController.shared.start() }
    }
}
