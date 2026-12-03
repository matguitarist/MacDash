# MacDash

Turn an old Android phone into a live stats and control panel for your Mac. Both sides are native: **Swift** menu bar agent on the Mac, **Kotlin/Compose** app on the phone. No Electron, no WebView, no cloud.

> Working name. Inspired by [PhoneBox](https://github.com/ersinkoc/phonebox) (the panel idea) and [Vorssaint](https://github.com/vorssaint/vorssaint-utils) (which macOS APIs to read). No code is copied from either: Vorssaint is GPL-3.0, and copying it would make this project GPL too.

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
├── agent/                      Swift package (macOS 14+)
│   └── Sources/MacDashAgent/
│       ├── App/                menu bar UI, controller, pairing code
│       ├── Server/             WebSocket server + Bonjour (Network.framework)
│       ├── Metrics/            CPU, memory, GPU, network, disk samplers
│       ├── Actions/            actions.json store + runner (apps, URLs, keys, media, shell)
│       └── Protocol/           message types
├── panel/                      Android app (minSdk 24 → old phones welcome)
│   └── app/src/main/java/com/matguitarist/macdash/panel/
│       ├── data/               WebSocket client, Bonjour discovery, settings, messages
│       └── ui/                 dashboard, connect screen, widgets
├── scripts/
│   ├── build-agent-app.sh      builds "MacDash Agent.app" (LSUIElement, ad-hoc signed)
│   └── usb-connect.sh          adb reverse tcp:8765
└── PROTOCOL.md
```

## Quick start

### 1. Mac agent

```bash
cd agent
swift run            # quick test; a gauge icon appears in the menu bar
```

For real use, build the app bundle so permissions attach to MacDash instead of your terminal:

```bash
./scripts/build-agent-app.sh
open "build/MacDash Agent.app"
```

Then click the menu bar icon → **Grant Accessibility** (needed for key and media actions).

### 2. Phone panel

1. Open `panel/` in Android Studio and let Gradle sync
2. Enable USB debugging on the phone, plug it in, press **Run**

### 3. Connect

**USB (recommended):**
```bash
./scripts/usb-connect.sh     # needs adb: brew install android-platform-tools
```
Then tap **Connect over USB** on the phone.

**Wi-Fi:** the Mac shows up automatically under *Wi-Fi* (Bonjour). Tap it, type the **pairing code** from the menu bar, then tap **Connect over Wi-Fi**.

The phone remembers the last connection and reconnects on its own (cable unplugged, Mac asleep, agent restarted).

## Customizing buttons

Menu bar → **Edit Actions…** opens `~/Library/Application Support/MacDash/actions.json`. Edit it, then **Reload Actions**; the phone updates immediately. Action kinds: `openApp`, `openURL`, `shortcut`, `keys`, `media`, `shell`. See [PROTOCOL.md](PROTOCOL.md#actions-file).

## Status (v0.5)

**Built and checked (2026-12-01, 0.2.0):** the agent builds clean (`swift build`, `build-agent-app.sh`); the panel builds with no Kotlin warnings (JDK 21, `./gradlew :app:assembleDebug`). The agent was tested over the real protocol, over loopback and over the LAN with no token, a wrong token, and the right one. The panel was run on a Pixel 7 Pro over USB: live stats, Bonjour discovery, auto-reconnect, and action buttons (success flash) all work.

**Features:**
- Claude alerts (0.5.0): the phone chimes and shows "Your turn" when a session hands the turn back; tap it, or a session on the Claude page, to bring its terminal tab forward on the Mac (Accessibility). The bell on the Claude page turns the chime off
- Thimble page (0.5.0): Today and Inbox from Thimble; tap the circle to complete a task, with Undo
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
- [x] Claude alerts, Thimble page, Controls page, screen care (0.5.0)
- [ ] Now Playing for YouTube in the browser
- [ ] TLS with a certificate pinned by QR code
- [ ] Ping / jitter tile (gateway, ISP, 1.1.1.1)
- [ ] Unraid and Ollama tiles
- [ ] Configurable layout from the phone

## Notes

- **targetSdk is 35** on purpose. Newer targets enforce Android's local-network permission, which would need a runtime prompt before Wi-Fi works.
- **Cleartext WebSocket** for now (`usesCleartextTraffic`). Fine over USB; on Wi-Fi the pairing code keeps strangers out but traffic isn't encrypted.
- The agent only samples while a panel is connected, so it idles at ~0% CPU otherwise.
