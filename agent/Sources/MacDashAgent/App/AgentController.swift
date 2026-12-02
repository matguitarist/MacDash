// Glue between the server and the menu bar UI.

import AppKit
import ApplicationServices
import Combine

@MainActor
final class AgentController: ObservableObject {
    static let shared = AgentController()

    @Published private(set) var isListening = false
    @Published private(set) var serverError: String?
    @Published private(set) var clients: [ClientSummary] = []
    @Published private(set) var actionsError: String?
    @Published private(set) var accessibilityGranted = AXIsProcessTrusted()
    let pairingToken = PairingToken.loadOrCreate()
    let port = DashServer.defaultPort

    private let actionStore = ActionStore()
    private lazy var server = DashServer(pairingToken: pairingToken, actionStore: actionStore)

    func start() {
        actionsError = actionStore.reload()
        server.onListeningChanged = { [weak self] listening, error in
            self?.isListening = listening
            self?.serverError = error
        }
        server.onClientsChanged = { [weak self] clients in
            self?.clients = clients
        }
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
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        accessibilityGranted = AXIsProcessTrustedWithOptions(options)
    }

    func refreshAccessibilityStatus() {
        accessibilityGranted = AXIsProcessTrusted()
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
