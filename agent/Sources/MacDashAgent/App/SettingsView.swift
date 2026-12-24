// The Settings window (Command-Comma), one tab per topic.

import AppShellUpdates
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, phone, permissions, appearance, updates

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .phone: String(localized: "Phone")
        case .permissions: String(localized: "Permissions")
        case .appearance: String(localized: "Appearance")
        case .updates: String(localized: "Updates")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .phone: "candybarphone"
        case .permissions: "hand.raised"
        case .appearance: "paintpalette"
        case .updates: "arrow.down.circle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var controller: AgentController

    var body: some View {
        TabView(selection: $controller.settingsTab) {
            ForEach(SettingsTab.allCases) { tab in
                page(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .noInitialFocus()
        .onAppear { controller.refreshStatus() }
        // Back from System Settings, where a permission may have changed.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            controller.refreshStatus()
        }
    }

    private func page(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings(controller: controller)
            case .phone: PhoneSettings(controller: controller)
            case .permissions: PermissionSettings(controller: controller)
            case .appearance: AppearanceSettings()
            case .updates: UpdatesSection()
            }
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: 520)
    }
}

private struct GeneralSettings: View {
    @ObservedObject var controller: AgentController

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { controller.opensAtLogin }, set: { controller.setOpensAtLogin($0) })) {
                Text("Open at Login")
                Text(controller.loginItemNote ?? String(localized: "The phone reconnects on its own after a restart."))
            }
            .disabled(!controller.canOpenAtLogin)
            if controller.loginNeedsApproval {
                Button("Open Login Items…") { controller.openLoginItemsSettings() }
            }
        }
        if !controller.installedTerminals.isEmpty {
            Section {
                Picker(selection: Binding(get: { controller.terminal }, set: { controller.chooseTerminal($0) })) {
                    ForEach(controller.installedTerminals) { Text($0.name).tag($0) }
                } label: {
                    Text("Terminal button opens")
                    Text("Only terminals installed on this Mac are listed.")
                }
            }
        }
        LanguagePicker()
    }
}

private struct PhoneSettings: View {
    @ObservedObject var controller: AgentController

    var body: some View {
        Section {
            if let qr = controller.pairingQR {
                HStack(alignment: .top, spacing: Space.lg) {
                    PairingQR(image: qr)
                    Text("In MacDash on the phone, tap **Scan QR code**. The connection is encrypted.")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            LabeledContent {
                Text(verbatim: controller.pairingToken)
                    .font(.system(.title3, design: .monospaced).weight(.semibold))
                    .textSelection(.enabled)
                Button("Copy") { controller.copyPairingCode() }
            } label: {
                Text("Pairing code")
                Text("Typing the code instead of scanning also works, but that connection isn’t encrypted.")
            }
        } header: {
            Text("Connect over Wi-Fi")
        }
        Section {
            LabeledContent {
                Button("Copy") { controller.copyUSBCommand() }
            } label: {
                Text(verbatim: controller.usbCommand)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                Text("Run this in a terminal with the phone plugged in, then tap Connect over USB on the phone. It needs no code.")
            }
        } header: {
            Text("Connect over USB")
        }
        Section {
            if controller.clients.isEmpty {
                Text("No phone is connected.").foregroundStyle(.secondary)
            } else {
                ForEach(controller.clients) { ClientRow(client: $0) }
            }
        } header: {
            Text("Connected Phones")
        } footer: {
            ServerStatus(controller: controller).font(.caption)
        }
    }
}

private struct PermissionSettings: View {
    @ObservedObject var controller: AgentController

    var body: some View {
        Section {
            row("Accessibility", granted: controller.accessibilityGranted,
                note: "Lets the phone’s buttons press keys and media keys, and bring a Claude session’s terminal tab forward.") {
                controller.requestAccessibility()
                controller.openPrivacySettings("Privacy_Accessibility")
            }
            if let granted = controller.fullDiskAccess {
                row("Full Disk Access", granted: granted,
                    note: "Only used to read when Time Machine last backed up. Without it, the phone hides that line.") {
                    controller.openPrivacySettings("Privacy_AllFiles")
                }
            }
        } footer: {
            Text("macOS may ask to reopen MacDash after you turn one on.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func row(_ title: LocalizedStringKey, granted: Bool, note: LocalizedStringKey, open: @escaping () -> Void) -> some View {
        LabeledContent {
            if granted {
                Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Open System Settings…", action: open)
            }
        } label: {
            Text(title)
            Text(note)
        }
    }
}

// MARK: - Shared with the panel under the menu bar icon

struct PairingQR: View {
    let image: NSImage

    var body: some View {
        Image(nsImage: image)
            .interpolation(.none)
            .resizable()
            .frame(width: 156, height: 156)
            .padding(Space.sm)
            // White in dark mode too: phones need the contrast.
            .background(Color.white, in: RoundedRectangle(cornerRadius: Radius.control))
            .accessibilityLabel(Text("Pairing QR code"))
    }
}

struct ServerStatus: View {
    @ObservedObject var controller: AgentController

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Label(controller.isListening ? String(localized: "Listening on port \(String(controller.port))")
                                         : String(localized: "Server stopped"),
                  systemImage: controller.isListening ? "dot.radiowaves.left.and.right" : "xmark.octagon")
                .foregroundStyle(controller.isListening ? Color.green : Color.red)
            if let error = controller.serverError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
    }
}

struct ClientRow: View {
    let client: ClientSummary

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: client.label).lineLimit(1)
                Text(details).font(.caption).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: client.link == .usb ? "cable.connector" : "wifi")
                .frame(width: Space.xl) // so the names line up
        }
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        let time = client.since.formatted(date: .omitted, time: .shortened)
        return switch client.link {
        case .usb: String(localized: "USB, since \(time)")
        case .wifi: String(localized: "Wi-Fi, not encrypted, since \(time)")
        case .encryptedWiFi: String(localized: "Encrypted Wi-Fi, since \(time)")
        }
    }
}
