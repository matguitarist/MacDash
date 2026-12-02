// Glue between the server and the menu bar UI.

import AppKit
import ApplicationServices
import Combine
import ServiceManagement

@MainActor
final class AgentController: ObservableObject {
    static let shared = AgentController()

    @Published private(set) var isListening = false
    @Published private(set) var serverError: String?
    @Published private(set) var clients: [ClientSummary] = []
    @Published private(set) var actionsError: String?
    @Published private(set) var accessibilityGranted = AXIsProcessTrusted()
    @Published private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled
    /// Why the login item isn't on, or what's still needed; nil when all is well.
    @Published private(set) var loginItemNote: String?
    /// macOS waits for the owner to allow the login item in System Settings.
    @Published private(set) var loginNeedsApproval = false
    @Published private(set) var installedTerminals: [TerminalApp] = TerminalApps.installed
    @Published private(set) var terminal: TerminalApp = TerminalApps.preferred
    let pairingToken = PairingToken.loadOrCreate()
    let port = DashServer.defaultPort

    private let actionStore = ActionStore()
    private lazy var server = DashServer(
        pairingToken: pairingToken,
        actionStore: actionStore,
        onListeningChanged: { [weak self] listening, error in
            self?.isListening = listening
            self?.serverError = error
        },
        onClientsChanged: { [weak self] clients in
            self?.clientsChanged(clients)
        })
    private lazy var nowPlaying = NowPlayingMonitor(box: server.nowPlayingBox)
    private lazy var claude = ClaudeMonitor(box: server.claudeBox)

    /// Now Playing is only asked while a panel is there to show it.
    private func clientsChanged(_ clients: [ClientSummary]) {
        self.clients = clients
        if clients.isEmpty {
            nowPlaying.stop()
            claude.stop()
        } else {
            nowPlaying.start()
            claude.start()
        }
    }

    func start() {
        actionsError = actionStore.reload()
        server.start()
    }

    func reloadActions() {
        server.reloadActions { [weak self] error in self?.actionsError = error }
    }

    func revealActionsFile() {
        NSWorkspace.shared.activateFileViewerSelecting([ActionStore.configURL])
    }

    /// Shows the system prompt that adds this app to the Accessibility list.
    func requestAccessibility() {
        // The value of kAXTrustedCheckOptionPrompt. The global is a C `var`, which
        // Swift 6 rejects as shared mutable state, so its constant string is used.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        accessibilityGranted = AXIsProcessTrustedWithOptions(options)
    }

    func refreshAccessibilityStatus() {
        accessibilityGranted = AXIsProcessTrusted()
    }

    // MARK: - Terminal

    func refreshTerminals() {
        installedTerminals = TerminalApps.installed
        terminal = TerminalApps.preferred
    }

    func chooseTerminal(_ app: TerminalApp) {
        TerminalApps.choose(app)
        terminal = app
    }

    // MARK: - Open at Login

    /// Only a real app bundle can be a login item; `swift run` gives a bare binary.
    var canOpenAtLogin: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            loginItemNote = error.localizedDescription
        }
        refreshLoginItemStatus()
    }

    func refreshLoginItemStatus() {
        let status = SMAppService.mainApp.status
        opensAtLogin = status == .enabled
        loginNeedsApproval = canOpenAtLogin && status == .requiresApproval
        if !canOpenAtLogin {
            loginItemNote = String(localized: "Available in MacDash Agent.app (scripts/build-agent-app.sh).")
        } else if status == .requiresApproval {
            loginItemNote = String(localized: "Allow MacDash Agent in System Settings › Login Items.")
        } else if status == .enabled || status == .notRegistered {
            loginItemNote = nil
        }
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func quit() {
        server.stop()
        NSApp.terminate(nil)
    }
}

/// Short code the phone must send when connecting over Wi-Fi.
/// Stored in UserDefaults so it survives restarts.
enum PairingToken {
    private static let defaultsKey = "pairingToken"
    // No 0/O or 1/I so it's easy to type on the phone.
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    static func loadOrCreate() -> String {
        if let existing = UserDefaults.standard.string(forKey: defaultsKey) { return existing }
        let token = String((0..<6).map { _ in alphabet.randomElement()! })
        UserDefaults.standard.set(token, forKey: defaultsKey)
        return token
    }
}
