// The small window shown when clicking the menu bar icon.

import SwiftUI

struct MenuContentView: View {
    @ObservedObject var controller: AgentController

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
            HStack {
                Spacer()
                Button("Quit MacDash") { controller.quit() }
                    .keyboardShortcut("q")
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear { controller.refreshAccessibilityStatus() }
    }

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(controller.isListening ? "Listening on port \(String(controller.port))" : "Server stopped",
                  systemImage: controller.isListening ? "dot.radiowaves.left.and.right" : "xmark.octagon")
                .foregroundStyle(controller.isListening ? Color.green : Color.red)
            if let error = controller.serverError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
    }

    private var pairingSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Wi-Fi pairing code").font(.caption).foregroundStyle(.secondary)
            Text(controller.pairingToken)
                .font(.system(.title2, design: .monospaced).weight(.semibold))
                .textSelection(.enabled)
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
                    Label(client.label, systemImage: client.isUSB ? "cable.connector" : "wifi")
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
            HStack {
                Button("Edit Actions…") { controller.revealActionsFile() }
                Button("Reload Actions") { controller.reloadActions() }
            }
            if let error = controller.actionsError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
    }
}
