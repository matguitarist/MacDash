// The small window shown when clicking the menu bar icon.

import SwiftUI

struct MenuContentView: View {
    @ObservedObject var controller: AgentController
    @Environment(\.openWindow) private var openWindow
    @State private var showQR = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            serverSection
            Divider()
            pairingSection
            Divider()
            clientsSection
            Divider()
            actionsSection
            Divider()
            loginSection
            Divider()
            HStack {
                Spacer()
                Button("Quit MacDash") { controller.quit() }
                    .keyboardShortcut("q")
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear {
            controller.refreshAccessibilityStatus()
            controller.refreshLoginItemStatus()
            controller.refreshTerminals()
            controller.refreshPairingQR()
        }
    }

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(controller.isListening ? String(localized: "Listening on port \(String(controller.port))")
                                         : String(localized: "Server stopped"),
                  systemImage: controller.isListening ? "dot.radiowaves.left.and.right" : "xmark.octagon")
                .foregroundStyle(controller.isListening ? Color.green : Color.red)
            if let error = controller.serverError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
    }

    private var pairingSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Wi-Fi pairing code").font(.caption).foregroundStyle(.secondary)
                    Text(controller.pairingToken)
                        .font(.system(.title2, design: .monospaced).weight(.semibold))
                        .textSelection(.enabled)
                }
                Spacer()
                if controller.pairingQR != nil {
                    Button(showQR ? String(localized: "Hide QR") : String(localized: "Show QR")) {
                        showQR.toggle()
                    }
                    .controlSize(.small)
                }
            }
            if showQR, let qr = controller.pairingQR {
                HStack {
                    Spacer()
                    Image(nsImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 156, height: 156)
                        .padding(8)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 8))
                    Spacer()
                }
                Text("Scan in MacDash on your phone to connect over encrypted Wi-Fi.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("USB (adb reverse) doesn't need a code.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var clientsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Connected panels").font(.caption).foregroundStyle(.secondary)
            if controller.clients.isEmpty {
                Text("None").foregroundStyle(.secondary)
            } else {
                ForEach(controller.clients) { client in
                    Label {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: client.label).lineLimit(1)
                            Text(details(of: client)).font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: client.link == .usb ? "cable.connector" : "wifi")
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func details(of client: ClientSummary) -> String {
        let time = client.since.formatted(date: .omitted, time: .shortened)
        return switch client.link {
        case .usb: String(localized: "USB, since \(time)")
        case .wifi: String(localized: "Wi-Fi, not encrypted, since \(time)")
        case .encryptedWiFi: String(localized: "Encrypted Wi-Fi, since \(time)")
        }
    }

    private var loginSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Open at Login", isOn: Binding(
                get: { controller.opensAtLogin },
                set: { controller.setOpensAtLogin($0) }))
                .toggleStyle(.checkbox)
                .disabled(!controller.canOpenAtLogin)
                .help("Start MacDash Agent when you log in, so the panel reconnects after a restart.")
            if let note = controller.loginItemNote {
                Text(note).font(.caption).foregroundStyle(.secondary)
                if controller.loginNeedsApproval {
                    Button("Open Login Items…") { controller.openLoginItemsSettings() }
                        .controlSize(.small)
                }
            }
        }
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !controller.accessibilityGranted {
                Button {
                    controller.requestAccessibility()
                } label: {
                    Label("Grant Accessibility (for keys & media)", systemImage: "exclamationmark.triangle")
                }
            }
            if controller.installedTerminals.count > 1 {
                Picker("Terminal button opens", selection: Binding(
                    get: { controller.terminal },
                    set: { controller.chooseTerminal($0) })) {
                    ForEach(controller.installedTerminals) { Text($0.name).tag($0) }
                }
                .pickerStyle(.menu)
                .help("The app the panel's Terminal button opens. Only terminals installed on this Mac are listed.")
            }
            Button("Edit Actions…") {
                openWindow(id: ActionsEditor.windowID)
                // A menu bar app isn't frontmost: bring the window forward.
                NSApp.activate()
            }
            .help("Add, change and reorder the buttons on the phone")
            if let error = controller.actionsError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
    }
}
