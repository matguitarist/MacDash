// The small panel under the menu bar icon: is it running, who is connected, how to connect.
// Everything set once is in Settings.

import AppShellUpdates
import SwiftUI

struct MenuContentView: View {
    @ObservedObject var controller: AgentController
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State var showQR = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            ServerStatus(controller: controller)
            Divider()
            pairingSection
            Divider()
            clientsSection
            Divider()
            footer
        }
        .padding(Space.lg)
        .frame(width: 320)
        .onAppear { controller.refreshStatus() }
    }

    private var pairingSection: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Wi-Fi pairing code").font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: controller.pairingToken)
                        .font(.system(.title2, design: .monospaced).weight(.semibold))
                        .textSelection(.enabled)
                }
                Spacer()
                if controller.pairingQR != nil {
                    Button(showQR ? String(localized: "Hide QR") : String(localized: "Show QR")) { showQR.toggle() }
                }
            }
            if showQR, let qr = controller.pairingQR {
                PairingQR(image: qr).frame(maxWidth: .infinity)
                Text("Scan in MacDash on your phone to connect over encrypted Wi-Fi.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var clientsSection: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Connected Phones").font(.caption).foregroundStyle(.secondary)
            if controller.clients.isEmpty {
                Text("None").foregroundStyle(.secondary)
            } else {
                ForEach(controller.clients) { ClientRow(client: $0) }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            if !controller.accessibilityGranted {
                Button { showSettings(.permissions) } label: {
                    Label("Grant Accessibility (for keys & media)", systemImage: "exclamationmark.triangle")
                }
            }
            if let error = controller.actionsError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            HStack {
                Button("Edit Actions…") { show { openWindow(id: ActionsEditor.windowID) } }
                    .help("Add, change and reorder the buttons on the phone")
                Button("Settings…") { showSettings(nil) }
                    .keyboardShortcut(",")
            }
            HStack {
                Menu("More") {
                    Button("MacDash Help") { show { openWindow(id: HelpWindowView.windowID) } }
                    CheckForUpdatesButton()
                    Divider()
                    Button("About MacDash") { AppInfo.showAbout() }
                }
                .fixedSize()
                Spacer()
                Button("Quit MacDash") { controller.quit() }
                    .keyboardShortcut("q")
            }
        }
    }

    private func showSettings(_ tab: SettingsTab?) {
        if let tab { controller.settingsTab = tab }
        show { openSettings() }
    }

    private func show(_ open: () -> Void) {
        DockPresence.shared.willOpenWindow()
        open()
    }
}
