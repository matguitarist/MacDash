// The self-test (tools/selftest.sh): what only the running app can prove. AppTestKit refuses to run
// without APP_STORE in /tmp.

import AppKit
import AppShellUpdates
import AppTestKit
import SwiftUI

extension SelfTest {
    static func runIfRequested(controller: AgentController, openSettings: OpenSettingsAction) {
        guard CommandLine.arguments.contains("--selftest") else { return }
        run {
            check("no Dock icon while no window is open", NSApp.activationPolicy() == .accessory)

            DockPresence.shared.willOpenWindow()
            openSettings()
            await check("Settings opens", within: .seconds(5)) { settingsWindow != nil }
            await check("a window brings the Dock icon and menus", within: .seconds(5)) { NSApp.activationPolicy() == .regular }

            // The Phone menu and the standard ones, by what's in them, so it holds in French too.
            let menus = NSApp.mainMenu?.items.compactMap(\.submenu) ?? []
            func item(_ title: String) -> NSMenuItem? { menus.flatMap(\.items).first { $0.title == title } }
            check("Phone menu", item(String(localized: "Edit Actions…")) != nil
                && item(String(localized: "Show Pairing Code…")) != nil
                && item(String(localized: "Copy Pairing Code")) != nil)
            // The Window menu lists the Help window under the same title, without the shortcut.
            check("Help is ⌘?", menus.flatMap(\.items).contains {
                $0.title == String(localized: "MacDash Help") && $0.keyEquivalent == "?"
            })
            check("About", item(String(localized: "About MacDash")) != nil)

            check("updates stay off in a test run", !AppUpdater.shared.isAvailable)
            check("the update key and feed are real", AppUpdater.isReady(info: Bundle.main.infoDictionary ?? [:],
                                                                         bundleURL: Bundle.main.bundleURL, env: [:]))
            check("this version has release notes", WhatsNew.bundled(WhatsNew.currentVersion) != nil)
            check("every Help topic has text", MacDashHelp.articles.allSatisfy { !$0.sections.isEmpty })

            settingsWindow?.close()
            await check("closing the last window removes them", within: .seconds(5)) { NSApp.activationPolicy() == .accessory }
        }
    }

    private static var settingsWindow: NSWindow? { NSApp.windows.first(where: DockPresence.counts) }
}
