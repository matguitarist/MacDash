// Help › MacDash Help (⌘?): how each part works, one topic at a time.

import AppShellKit

enum MacDashHelp {
    static let articles: [HelpArticle] = [
        HelpArticle(id: "start", title: String(localized: "Getting Started"), symbol: "sparkles", sections: [
            HelpSectionContent(paragraphs: [
                    String(localized: "MacDash turns an Android phone into a panel for this Mac: live figures, buttons, alerts, and your Claude, Gemini and Slipway activity."),
                ]),
            HelpSectionContent(bullets: [
                    String(localized: "Install the MacDash app on the phone: choose **Phone › Get the Phone App** and download the APK. It needs Android 7 or later."),
                    String(localized: "Connect it by QR code or by USB. See **Connecting a Phone**."),
                    String(localized: "Leave the phone on its charger beside the Mac. It reconnects on its own."),
                ]),
            HelpSectionContent(paragraphs: [
                    String(localized: "MacDash stays in the menu bar. Its Dock icon and menus only appear while one of its windows is open."),
                ]),
        ]),
        HelpArticle(id: "connect", title: String(localized: "Connecting a Phone"), symbol: "qrcode", sections: [
            HelpSectionContent(heading: String(localized: "Wi-Fi, encrypted"), paragraphs: [
                    String(localized: "In MacDash on the phone, tap **Scan QR code** and point it at the code in **Settings › Phone**. The phone then only trusts this Mac."),
                ]),
            HelpSectionContent(heading: String(localized: "Wi-Fi, with the code"), paragraphs: [
                    String(localized: "You can also pick the Mac in the phone’s list and type the pairing code. This connection isn’t encrypted, so keep it for a network you trust."),
                ]),
            HelpSectionContent(heading: String(localized: "USB"), paragraphs: [
                    String(localized: "Turn on USB debugging on the phone, plug it in, and run the command shown in **Settings › Phone** (it needs adb). Then tap **Connect over USB**. No code is needed."),
                ]),
            HelpSectionContent(heading: String(localized: "If the phone doesn’t connect"), bullets: [
                    String(localized: "Both must be on the same Wi-Fi network."),
                    String(localized: "Allow MacDash in **System Settings › Privacy & Security › Local Network**."),
                    String(localized: "The Mac’s address may have changed: scan the QR code again."),
                ]),
        ]),
        HelpArticle(id: "pages", title: String(localized: "What the Phone Shows"), symbol: "candybarphone", sections: [
            HelpSectionContent(bullets: [
                    String(localized: "**Dashboard**: processor, graphics, power, memory, network, disks, and your buttons. Tap a tile for its last hour. For the processor, memory and power you also see what uses the most, and can quit it."),
                    String(localized: "**Claude** and **Gemini**: sessions on this Mac, plan limits, and today’s tokens. The phone chimes when a session waits for you. Tap it to bring its terminal tab forward."),
                    String(localized: "**Slipway**: your tasks, when the Slipway app is on this Mac."),
                    String(localized: "**Controls**: sound, microphone, keep awake, lock, and which alerts to show."),
                ]),
            HelpSectionContent(paragraphs: [
                    String(localized: "When you leave the Mac, the phone rests on a dim clock. Tap it to wake the panel."),
                ]),
        ]),
        HelpArticle(id: "alerts", title: String(localized: "Alerts"), symbol: "bell.badge", sections: [
            HelpSectionContent(paragraphs: [
                    String(localized: "The phone chimes and shows a banner when something on the Mac needs a look:"),
                ], bullets: [
                    String(localized: "the Mac is running hot"),
                    String(localized: "a disk has less than 10% free"),
                    String(localized: "swap grew by 2 GB in 10 minutes"),
                    String(localized: "the last Time Machine backup failed"),
                ]),
            HelpSectionContent(paragraphs: [
                    String(localized: "Turn each kind on or off on the phone: **Controls › Mac alerts**."),
                ]),
        ]),
        HelpArticle(id: "actions", title: String(localized: "Your Buttons"), symbol: "square.grid.2x2", sections: [
            HelpSectionContent(paragraphs: [
                    String(localized: "Choose **Phone › Edit Actions** to add, change or reorder the buttons. A button can open an app or a link, run a shortcut or a command, press keys, or open your terminal."),
                    String(localized: "On the phone, hold a button and drag it to move it. The phone can move buttons, but never add or change one."),
                ]),
        ]),
        HelpArticle(id: "permissions", title: String(localized: "Permissions and Privacy"), symbol: "hand.raised", sections: [
            HelpSectionContent(bullets: [
                    String(localized: "**Accessibility** lets buttons press keys, and brings a session’s terminal tab forward."),
                    String(localized: "**Full Disk Access** is only used to read when Time Machine last backed up."),
                    String(localized: "**Music and Spotify** are asked what is playing, while a phone is connected."),
                ]),
            HelpSectionContent(paragraphs: [
                    String(localized: "Everything goes straight from this Mac to your phone. There is no account and no server. Prompts and replies from Claude and Gemini never leave the Mac."),
                ]),
        ]),
        HelpArticle(id: "shortcuts", title: String(localized: "Keyboard Shortcuts"), symbol: "keyboard", sections: [
            HelpSectionContent(shortcuts: [
                    HelpShortcut("⌘E", String(localized: "Edit Actions")),
                    HelpShortcut("⇧⌘P", String(localized: "Show Pairing Code")),
                    HelpShortcut("⌘,", String(localized: "Settings")),
                    HelpShortcut("⌘?", String(localized: "MacDash Help")),
                    HelpShortcut("⌘Q", String(localized: "Quit MacDash")),
                ]),
            HelpSectionContent(paragraphs: [
                    String(localized: "They work while a MacDash window is open."),
                ]),
        ]),
    ]
}
