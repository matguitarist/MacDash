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
    /// The phone's buttons, in order. The Actions window edits them.
    @Published private(set) var actions: [DashAction] = []
    private var saveTask: Task<Void, Never>?
    @Published private(set) var accessibilityGranted = AXIsProcessTrusted()
    @Published private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled
    /// Why the login item isn't on, or what's still needed; nil when all is well.
    @Published private(set) var loginItemNote: String?
    /// macOS waits for the owner to allow the login item in System Settings.
    @Published private(set) var loginNeedsApproval = false
    @Published private(set) var installedTerminals: [TerminalApp] = TerminalApps.installed
    @Published private(set) var terminal: TerminalApp = TerminalApps.preferred
    /// nil when Time Machine was never set up: there's nothing to read, so nothing to allow.
    @Published private(set) var fullDiskAccess: Bool? = TimeMachineSampler.canReadPreferences()
    @Published var settingsTab = SettingsTab.general
    let pairingToken = AgentEnvironment.isTestRun ? "K7QX4M" : PairingToken.loadOrCreate()
    let port = AgentEnvironment.port
    let tlsPort = AgentEnvironment.tlsPort
    let tlsIdentity = TLSIdentity.loadOrCreate()
    @Published private(set) var pairingQR: NSImage?

    private let actionStore = ActionStore()
    private lazy var server = DashServer(
        port: port,
        tlsPort: tlsPort,
        tlsIdentity: tlsIdentity,
        pairingToken: pairingToken,
        actionStore: actionStore,
        onListeningChanged: { [weak self] listening, error in
            self?.isListening = listening
            self?.serverError = error
        },
        onClientsChanged: { [weak self] clients in
            self?.clientsChanged(clients)
        },
        onActionsReordered: { [weak self] actions in
            guard let self, saveTask == nil else { return }
            self.actions = actions
        })
    private lazy var nowPlaying = NowPlayingMonitor(box: server.nowPlayingBox)
    private lazy var claude = ClaudeMonitor(box: server.claudeBox)
    private lazy var gemini = GeminiMonitor(box: server.geminiBox)
    private lazy var tasks = TasksMonitor(box: server.tasksBox)

    /// Now Playing is only asked while a panel is there to show it.
    private func clientsChanged(_ clients: [ClientSummary]) {
        self.clients = clients
        if clients.isEmpty {
            nowPlaying.stop()
            claude.stop()
            gemini.stop()
            tasks.stop()
        } else {
            nowPlaying.start()
            claude.start()
            gemini.start()
            tasks.start()
        }
    }

    func start() {
        actionsError = actionStore.reload()
        actions = actionStore.actions
        guard !AgentEnvironment.isTestRun else {
            // Snapshots: sample phones, and no server.
            isListening = true
            clients = [
                ClientSummary(id: ObjectIdentifier(self), label: "Pixel 7 Pro", link: .encryptedWiFi, since: .now),
                ClientSummary(id: ObjectIdentifier(actionStore), label: "Galaxy S9", link: .usb, since: .now),
            ]
            return
        }
        server.start()
    }

    /// Reads actions.json again, for changes made to the file by hand.
    func reloadActions() {
        guard saveTask == nil else { return }
        server.reloadActions { [weak self] error in
            guard let self else { return }
            actionsError = error
            actions = actionStore.actions
        }
    }

    /// Replaces the list and saves it after a short pause, so typing a title
    /// doesn't rewrite the file and refresh the phone on every key.
    func setActions(_ new: [DashAction]) {
        actions = new
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveActionsNow()
        }
    }

    /// The same, as one step people can undo (add, delete, move).
    func setActions(_ new: [DashAction], undoManager: UndoManager?, actionName: String) {
        let old = actions
        setActions(new)
        let manager = undoManager
        manager?.registerUndo(withTarget: self) { controller in
            MainActor.assumeIsolated {
                controller.setActions(old, undoManager: manager, actionName: actionName)
            }
        }
        manager?.setActionName(actionName)
    }

    func saveActionsNow() {
        saveTask?.cancel()
        saveTask = nil
        server.saveActions(actions) { [weak self] error in self?.actionsError = error }
    }

    func runHere(_ action: DashAction) async -> ActionOutcome {
        await withCheckedContinuation { continuation in
            server.run(action) { continuation.resume(returning: $0) }
        }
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

    /// What can change outside the app, read again when Settings or the menu bar panel shows.
    func refreshStatus() {
        accessibilityGranted = AXIsProcessTrusted()
        fullDiskAccess = TimeMachineSampler.canReadPreferences()
        refreshLoginItemStatus()
        refreshTerminals()
        refreshPairingQR()
    }

    func openPrivacySettings(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Copying

    var usbCommand: String { "adb reverse tcp:\(port) tcp:\(port)" }

    func copyPairingCode() { copy(pairingToken) }
    func copyUSBCommand() { copy(usbCommand) }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: - Terminal

    func refreshTerminals() {
        installedTerminals = TerminalApps.installed
        terminal = TerminalApps.preferred
    }

    func refreshPairingQR() {
        guard let fingerprint = tlsIdentity?.fingerprint,
              let host = AgentEnvironment.isTestRun ? "192.168.1.20" : NetworkSampler().sample().localAddress else {
            pairingQR = nil
            return
        }
        let uri = TLSIdentity.pairingURI(host: host, port: tlsPort, token: pairingToken, fingerprint: fingerprint)
        pairingQR = QRCode.image(for: uri)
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
            loginItemNote = String(localized: "Available once MacDash is installed as an app.")
        } else if status == .requiresApproval {
            loginItemNote = String(localized: "Allow MacDash in System Settings › Login Items.")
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
    static let defaultsKey = "pairingToken"
    // No 0/O or 1/I so it's easy to type on the phone.
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    static func loadOrCreate() -> String {
        if let existing = UserDefaults.standard.string(forKey: defaultsKey) { return existing }
        let token = String((0..<6).map { _ in alphabet.randomElement()! })
        UserDefaults.standard.set(token, forKey: defaultsKey)
        return token
    }
}
