# MacDash

Turn an old Android phone into a live stats and control panel for your Mac. Both sides are native: **Swift** menu bar agent on the Mac, **Kotlin/Compose** app on the phone. No Electron, no WebView, no cloud.

> Inspired by [PhoneBox](https://github.com/ersinkoc/phonebox) (the panel idea) and [Vorssaint](https://github.com/vorssaint/vorssaint-utils) (which macOS APIs to read). No code is copied from either: Vorssaint is GPL-3.0, and copying it would make this project GPL too.

## How it works

```
┌──────────────────────┐   USB (adb reverse) or Wi-Fi   ┌───────────────────────┐
│ Mac agent (Swift)    │ ◄──── WebSocket, JSON, 1 Hz ──► │ Phone panel (Compose) │
│ menu bar app         │                                 │ full-screen, dark     │
│ · reads Mach/IOKit   │ ── hello / stats ─────────────► │ · CPU / GPU / RAM     │
│ · runs actions       │ ◄──────────────── runAction id ─ │ · network / disks     │
│ · Bonjour advertise  │                                 │ · action buttons      │
└──────────────────────┘                                 └───────────────────────┘
```

Details in [PROTOCOL.md](PROTOCOL.md).

## Project layout

```
MacDash/
├── agent/                      Swift package, the Mac app (macOS 15+)
│   └── Sources/MacDashAgent/
│       ├── App/                menu bar panel, Settings, menus, Help, self-test
│       ├── Server/             WebSocket server + Bonjour (Network.framework)
│       ├── Metrics/            CPU, memory, GPU, network, disk samplers
│       ├── Actions/            actions.json store + runner (apps, URLs, keys, media, shell)
│       └── Protocol/           message types
├── panel/                      Android app (minSdk 24 → old phones welcome)
│   └── app/src/main/java/com/matguitarist/macdash/panel/
│       ├── data/               WebSocket client, Bonjour discovery, settings, messages
│       └── ui/                 dashboard, connect screen, widgets
├── scripts/
│   ├── build-agent-app.sh      builds build/MacDash.app; --install puts it in /Applications
│   └── usb-connect.sh          adb reverse tcp:8765
├── tools/                      self-test, snapshots, French check, release
├── release-notes/              one file per version, shown by What's New
└── PROTOCOL.md
```

## Install

Both files are in the [latest release](https://github.com/matguitarist/MacDash/releases/latest).

1. **Mac** (macOS 15 or later): open `MacDash.dmg` and drag MacDash to Applications. A gauge appears in the menu bar. MacDash updates itself from then on.
2. **Phone** (Android 7 or later): download `MacDash-Panel-….apk` on the phone and open it. Android asks to allow the browser to install apps. The phone app doesn't update itself: install the new APK over the old one.

### Connect

- **Wi-Fi, encrypted:** in MacDash on the Mac, open **Settings › Phone**. On the phone, tap **Scan QR code** and point it at the code.
- **Wi-Fi by hand, not encrypted:** pick the Mac in the phone's list and type the **pairing code**.
- **USB:** turn on USB debugging, plug the phone in, run `adb reverse tcp:8765 tcp:8765` (`brew install android-platform-tools`), then tap **Connect over USB**. No code needed.

The phone remembers the last connection and reconnects on its own (cable unplugged, Mac asleep, app restarted).

**Permissions** are optional, and listed in Settings › Permissions: Accessibility for buttons that press keys, Full Disk Access to read when Time Machine last backed up.

## Privacy

Everything goes straight from the Mac to your phone: no account, no server, no analytics. Prompts and replies from Claude and Gemini never leave the Mac. The Mac app contacts GitHub once a day to look for an update; turn that off in Settings › Updates.

## Build it yourself

```bash
./scripts/build-agent-app.sh --install    # the Mac app, into /Applications (Xcode 26)
tools/selftest.sh                         # then tools/snap.sh for pictures of every window
```

The panel builds against [AndroidLib](https://github.com/matguitarist/AndroidLib), expected at `../../android/libraries/AndroidLib` from this folder (`panel/settings.gradle.kts`). With JDK 21: `cd panel && ./gradlew :app:assembleDebug`.

### Releasing

`tools/release.sh X.Y.Z` signs, notarizes and publishes the Mac app with its update feed. Then build the signed panel and add it: `gh release upload vX.Y.Z MacDash-Panel-X.Y.Z.apk`.

## Customizing buttons

Menu bar icon → **Edit Actions…** changes the buttons; the phone updates immediately. They are kept in `~/Library/Application Support/MacDash/actions.json`. Action kinds: `openApp`, `openURL`, `shortcut`, `keys`, `media`, `shell`. See [PROTOCOL.md](PROTOCOL.md#actions-file).

## Status (v0.9)

**Built and checked (2026-12-01, 0.2.0):** the agent builds clean (`swift build`, `build-agent-app.sh`); the panel builds with no Kotlin warnings (JDK 21, `./gradlew :app:assembleDebug`). The agent was tested over the real protocol, over loopback and over the LAN with no token, a wrong token, and the right one. The panel was run on a Pixel 7 Pro over USB: live stats, Bonjour discovery, auto-reconnect, and action buttons (success flash) all work.

**Features:**
- A real Mac app (0.9.0): Settings, Help, menus, What's New, and automatic updates
- Tile details (0.8.0): tap CPU, Memory, GPU, Power or Network for its last hour and the processes that use it most, with Quit
- Mac alerts (0.8.0): chime and banner when the Mac runs hot, a disk is almost full, swap grows fast or a backup failed. Each can be turned off on the Controls page
- Connected phones in the menu (0.8.0): name, USB or Wi-Fi, encrypted or not, since when
- Lighter (0.8.0): one connection per phone, none while the panel is hidden, slower readings while the Mac is locked
- Time Machine (0.7.0): "Backed up 2 h ago" in the Disks tile title, amber after a day, red when a backup failed, progress while one runs. The agent needs Full Disk Access for this (System Settings › Privacy & Security); without it the line is hidden
- Layout (0.7.0): in landscape the header is one line (name and address) and disks sit in two columns, so every tile and button fits on a 6.7" phone; in portrait the buttons take only their rows
- Claude alerts (0.5.0): the phone chimes and shows "Your turn" when a session hands the turn back; tap it, or a session on the Claude page, to bring its terminal tab forward on the Mac (Accessibility). The bell on the Claude page turns the chime off
- Slipway page (0.5.0): Now, In Review (0.8.0) and Inbox from Slipway; tap the circle to complete a task, with Undo
- Controls page (0.5.0): sound output, volume and mute, microphone mute, keep the Mac awake, lock, sleep displays
- Screen care (0.5.0): when the Mac is locked, idle 5 minutes, its displays asleep, or out of reach for a minute, the phone shows a dim clock that moves every minute; a tap wakes it. Pages shift by 2 dp every 3 minutes
- Claude page (0.3.0): swipe left for Claude Code sessions on the Mac (working, or waiting on you) and today's tokens by model
- Now Playing (0.3.0): what Music or Spotify plays, in the header with a progress bar
- Terminal button opens the terminal chosen in the menu bar (Ghostty, Terminal, iTerm2…; only installed ones are listed)
- Screenshot button sends F13 (Vorssaint's screenshot key)
- Open at Login checkbox in the menu bar
- Power tile (0.2.0): whole-Mac watts with a sparkline, chip and SSD temperatures (colored when macOS reports thermal pressure), GPU watts in the GPU tile
- CPU total + per core, memory (Activity Monitor's definition) + swap, GPU utilization, network up/down (Mbps), disk free per volume
- Sparklines (60 s history), landscape and portrait layouts, clock in the header
- Action buttons with success/failure flash
- USB via `adb reverse`, Wi-Fi via Bonjour + pairing code, auto-reconnect
- Screen stays on, system bars hidden

**Next ideas:**
- [x] Claude alerts, tasks page, Controls page, screen care (0.5.0)
- [ ] Now Playing for YouTube in the browser
- [x] TLS with a certificate pinned by QR code
- [ ] Ping / jitter tile (gateway, ISP, 1.1.1.1)
- [ ] Unraid and Ollama tiles
- [ ] Configurable layout from the phone
- [x] Tap a tile for details: 1-hour graph and top processes, with Quit
- [x] Threshold alerts (heat, disk almost full, swap, failed backup) with the chime
- [ ] Bluetooth device batteries (keyboard, mouse, AirPods)
- [ ] Next calendar event in the header
- [ ] Focus and Do Not Disturb on the Controls page
- [ ] Clipboard both ways
- [x] Connected phone shown in the menu bar menu
- [ ] Wake the Mac (Wake-on-LAN) from the dim clock
- [ ] Album art in Now Playing
- [ ] Night mode for the always-on clock
- [ ] Watch the phone's heat and battery
- [ ] Edit a button from the phone
- [ ] Switch between several Macs

## Notes

- **targetSdk is 35** on purpose. Newer targets enforce Android's local-network permission, which would need a runtime prompt before Wi-Fi works.
- **Cleartext WebSocket** (`usesCleartextTraffic`) is for USB and for typing the pairing code. Scanning the QR code encrypts the traffic.
- The agent only samples while a panel is connected, so it idles at ~0% CPU otherwise.

## License

[MIT](LICENSE)
