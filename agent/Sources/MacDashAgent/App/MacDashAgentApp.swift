// Menu bar entry point, the windows it opens, and the app's menus.

import AppKit
import AppShellUpdates
import AppTestKit
import SwiftUI

@main
struct MacDashAgentApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var controller: AgentController

    init() {
        AppInfo.noteUpgradeFromBeforeWhatsNew()
        _controller = StateObject(wrappedValue: AgentController.shared)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContentView(controller: controller)
                .themed()
        } label: {
            MenuBarIcon(controller: controller)
        }
        .menuBarExtraStyle(.window)

        Window(String(localized: "Actions"), id: ActionsEditor.windowID) {
            ActionsEditor(controller: controller)
                .themed()
        }
        .defaultSize(width: 720, height: 480)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .commands { AppCommands(controller: controller) }

        Window(String(localized: "MacDash Help"), id: HelpWindowView.windowID) {
            HelpWindowView(appName: AppInfo.name, articles: MacDashHelp.articles)
                .themed()
        }
        .defaultSize(width: 840, height: 600)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Window(String(localized: "What’s New"), id: AppInfo.whatsNewWindowID) {
            ReleaseNotesSheet(app: AppInfo.name, whatsNew: WhatsNewState.shared.shown ?? .sample, links: AppInfo.links)
                .themed()
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Settings {
            SettingsView(controller: controller)
                .themed()
        }
        .windowResizability(.contentSize)
    }
}

enum AppInfo {
    static let name = "MacDash"
    static let repository = "matguitarist/MacDash"
    static let links = RepositoryLinks(repository: repository)
    static let whatsNewWindowID = "whats-new"

    static func showAbout() {
        DockPresence.shared.willOpenWindow()
        AboutPanel.show([
            .text(String(localized: "Your Mac, on the old Android phone beside it.")),
            .links([("GitHub", links.home), (String(localized: "Releases"), links.releases)]),
        ])
    }

    /// Versions before 0.9.0 never recorded themselves, so What's New would take this Mac for a new
    /// install. A pairing code already there means it isn't. Runs before the code is first read.
    static func noteUpgradeFromBeforeWhatsNew(defaults: UserDefaults = .standard) {
        guard !WhatsNew.isTestRun, defaults.string(forKey: WhatsNew.lastSeenKey) == nil,
              defaults.string(forKey: PairingToken.defaultsKey) != nil else { return }
        defaults.set("0.8.0", forKey: WhatsNew.lastSeenKey)
    }
}

/// The icon in the menu bar. It is there from launch, so it also opens What's New after an update.
private struct MenuBarIcon: View {
    let controller: AgentController
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Image(systemName: "gauge.with.dots.needle.33percent")
            .accessibilityLabel(Text(verbatim: AppInfo.name))
            .task {
                Snapshot.runIfRequested(controller: controller, openSettings: openSettings)
                SelfTest.runIfRequested(controller: controller, openSettings: openSettings)
                if let pending = WhatsNew.pending() {
                    WhatsNewState.shared.shown = pending
                    DockPresence.shared.willOpenWindow()
                    openWindow(id: AppInfo.whatsNewWindowID)
                }
            }
    }
}

/// The menus, shown while a MacDash window is open.
private struct AppCommands: Commands {
    let controller: AgentController
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some Commands {
        CommandGroup(replacing: .newItem) {}
        CommandMenu("Phone") {
            Button("Edit Actions…", systemImage: "square.grid.2x2") { openWindow(id: ActionsEditor.windowID) }
                .keyboardShortcut("e")
            Divider()
            Button("Show Pairing Code…", systemImage: "qrcode") {
                controller.settingsTab = .phone
                openSettings()
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            Button("Copy Pairing Code", systemImage: "doc.on.doc") { controller.copyPairingCode() }
            Divider()
            Button("Get the Phone App", systemImage: "arrow.down.circle") { NSWorkspace.shared.open(AppInfo.links.latestRelease) }
        }
        StandardCommands(app: AppInfo.name, repository: AppInfo.repository,
                         updates: AppUpdates(isAvailable: AppUpdater.shared.isAvailable && AppUpdater.shared.canCheckForUpdates) {
                             AppUpdater.shared.checkForUpdates()
                         },
                         about: { AppInfo.showAbout() },
                         help: .window(HelpWindowView.windowID),
                         mainWindow: nil)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Also hides the Dock icon under `swift run`, which has no Info.plist to say LSUIElement.
        DockPresence.shared.start()
        _ = AppLanguage.atLaunch
        _ = AppUpdater.shared
        AgentController.shared.start()
    }

    /// Closing Settings leaves MacDash in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
