// Screenshot mode (tools/snap.sh): every Settings tab and window with sample data, light and dark, then quits.
// AppTestKit refuses to run without APP_STORE in /tmp.

import AppKit
import AppTestKit
import SwiftUI

enum Snapshot {
    static func runIfRequested(controller: AgentController, openSettings: OpenSettingsAction) {
        guard let run = SnapshotRun.requested(layoutData: { GridProbes.shared.layoutData(window: $0) }) else { return }
        Task {
            await run.start()
            run.settle = .seconds(0.8)
            await run.shootSettings(tabs: SettingsTab.allCases.map(\.rawValue),
                                    open: {
                                        DockPresence.shared.willOpenWindow()
                                        openSettings()
                                    },
                                    select: { controller.settingsTab = SettingsTab(rawValue: $0) ?? .general },
                                    window: { NSApp.windows.first { DockPresence.counts($0) } })
            await shoot(run, "menubar", size: nil) { MenuContentView(controller: controller, showQR: true) }
            await shoot(run, "actions", size: NSSize(width: 720, height: 480)) { ActionsEditor(controller: controller) }
            for topic in ["start", "connect", "alerts", "shortcuts"] {
                await shoot(run, "help-\(topic)", size: NSSize(width: 840, height: 600)) {
                    HelpWindowView(appName: AppInfo.name, articles: MacDashHelp.articles, initialTopicID: topic)
                }
            }
            await shoot(run, "whats-new", size: nil) {
                ReleaseNotesSheet(app: AppInfo.name, whatsNew: .sample, links: AppInfo.links)
            }
            run.finish()
        }
    }

    /// A view in a plain window of its own; nil sizes the window to the view.
    private static func shoot(_ run: SnapshotRun, _ name: String, size: NSSize?, @ViewBuilder _ view: () -> some View) async {
        guard run.wants(name) else { return }
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 200, y: 200), size: size ?? NSSize(width: 320, height: 400)),
                              styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = name
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view().themed())
        if size == nil { window.setContentSize(window.contentView?.fittingSize ?? .zero) }
        await run.forEachAppearance { look in
            await run.pause()
            await run.capture(name, look, window: window)
        }
        window.close()
    }
}
