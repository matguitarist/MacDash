// The Actions window: the phone's buttons in order on the left, the chosen one's
// settings on the right. Every change is saved and sent to the phone at once.

import AppKit
import SwiftUI

struct ActionsEditor: View {
    static let windowID = "actions"

    @ObservedObject var controller: AgentController
    @State private var selection: DashAction.ID?
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 300)
        } detail: {
            detail
        }
        .navigationTitle(String(localized: "Actions"))
        .frame(minWidth: 600, minHeight: 400)
        .onAppear {
            controller.reloadActions()
            if selection == nil { selection = controller.actions.first?.id }
        }
        // Leaving the window shouldn't wait out the save pause.
        .onDisappear { controller.saveActionsNow() }
        .noInitialFocus()
    }

    // MARK: - List

    private var sidebar: some View {
        List(selection: $selection) {
            ForEach(controller.actions) { action in
                Label(title(of: action), systemImage: ActionIcon.symbol(for: action.icon))
                    .tag(action.id)
                    .contextMenu { menu(for: action) }
            }
            .onMove { from, to in
                var list = controller.actions
                list.move(fromOffsets: from, toOffset: to)
                controller.setActions(list, undoManager: undoManager, actionName: String(localized: "Move Action"))
            }
        }
        .onDeleteCommand { if let selection { delete(selection) } }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Text("Drag to change the order on the phone.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.lg)
                .padding(.vertical, Space.sm)
        }
        .toolbar {
            ToolbarItem {
                Button { add() } label: { Label("Add Action", systemImage: "plus") }
                    .help("Add a button to the phone panel")
            }
        }
    }

    @ViewBuilder
    private func menu(for action: DashAction) -> some View {
        Button("Duplicate") { duplicate(action.id) }
        Divider()
        Button("Delete", role: .destructive) { delete(action.id) }
    }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        if let id = selection, let binding = binding(for: id) {
            ActionDetailForm(action: binding, controller: controller)
                .id(id)
                .toolbar {
                    ToolbarItem {
                        Button { controller.revealActionsFile() } label: {
                            Label("Show actions.json in Finder", systemImage: "folder")
                        }
                        .help("Show the file these buttons are saved in")
                    }
                }
        } else {
            ContentUnavailableView {
                Label("No Action Selected", systemImage: "hand.tap")
            } description: {
                Text("Choose a button on the left, or add one.")
            } actions: {
                Button("Add Action") { add() }
            }
        }
    }

    private func binding(for id: String) -> Binding<DashAction>? {
        guard let current = controller.actions.first(where: { $0.id == id }) else { return nil }
        return Binding {
            controller.actions.first { $0.id == id } ?? current
        } set: { edited in
            var list = controller.actions
            guard let index = list.firstIndex(where: { $0.id == id }) else { return }
            list[index] = edited
            controller.setActions(list)
        }
    }

    private func title(of action: DashAction) -> String {
        action.title.isEmpty ? String(localized: "Untitled") : action.title
    }

    // MARK: - Changes

    private func add() {
        let title = String(localized: "New Action")
        let id = ActionStore.newID(for: "action", existing: Set(controller.actions.map(\.id)))
        let action = DashAction(id: id, title: title, icon: ActionKind.openApp.defaultIcon, kind: .openApp, value: "")
        var list = controller.actions
        // After the selected one, else at the end.
        let index = list.firstIndex { $0.id == selection }.map { $0 + 1 } ?? list.endIndex
        list.insert(action, at: index)
        controller.setActions(list, undoManager: undoManager, actionName: String(localized: "Add Action"))
        selection = id
    }

    private func duplicate(_ id: String) {
        var list = controller.actions
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        var copy = list[index]
        copy = DashAction(id: ActionStore.newID(for: copy.id, existing: Set(list.map(\.id))),
                          title: copy.title, icon: copy.icon, kind: copy.kind, value: copy.value)
        list.insert(copy, at: index + 1)
        controller.setActions(list, undoManager: undoManager, actionName: String(localized: "Duplicate Action"))
        selection = copy.id
    }

    private func delete(_ id: String) {
        var list = controller.actions
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        list.remove(at: index)
        controller.setActions(list, undoManager: undoManager, actionName: String(localized: "Delete Action"))
        if selection == id {
            selection = list.isEmpty ? nil : list[min(index, list.count - 1)].id
        }
    }
}

/// The icon hints the phone knows (PROTOCOL.md), with the SF Symbol shown for each here.
struct ActionIcon: Identifiable {
    let hint: String
    let symbol: String
    let name: String
    var id: String { hint }

    static let all: [ActionIcon] = [
        ActionIcon(hint: "play", symbol: "playpause.fill", name: String(localized: "Play")),
        ActionIcon(hint: "previous", symbol: "backward.end.fill", name: String(localized: "Previous")),
        ActionIcon(hint: "next", symbol: "forward.end.fill", name: String(localized: "Next")),
        ActionIcon(hint: "volumeDown", symbol: "speaker.wave.1.fill", name: String(localized: "Volume Down")),
        ActionIcon(hint: "volumeUp", symbol: "speaker.wave.3.fill", name: String(localized: "Volume Up")),
        ActionIcon(hint: "mute", symbol: "speaker.slash.fill", name: String(localized: "Mute")),
        ActionIcon(hint: "terminal", symbol: "apple.terminal", name: String(localized: "Terminal")),
        ActionIcon(hint: "monitor", symbol: "display", name: String(localized: "Display")),
        ActionIcon(hint: "screenshot", symbol: "camera.viewfinder", name: String(localized: "Screenshot")),
        ActionIcon(hint: "windows", symbol: "rectangle.3.group", name: String(localized: "Windows")),
        ActionIcon(hint: "lock", symbol: "lock.fill", name: String(localized: "Lock")),
        ActionIcon(hint: "web", symbol: "globe", name: String(localized: "Web")),
        ActionIcon(hint: "app", symbol: "app", name: String(localized: "App")),
        ActionIcon(hint: "tap", symbol: "hand.tap", name: String(localized: "Tap")),
    ]

    static func symbol(for hint: String) -> String {
        all.first { $0.hint == hint }?.symbol ?? "hand.tap"
    }
}
