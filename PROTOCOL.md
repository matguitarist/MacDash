# MacDash protocol (v1)

JSON text frames over a WebSocket. The Mac agent is the server; the phone panel is the client.

- **Ports:** `8765` (plain) and `8766` (TLS) (TCP). For tests, `MACDASH_PORT` moves both (TLS is always the next one) and `MACDASH_HOME` moves the agent's files
- **Bonjour:** `_macdash._tcp` (service name = the Mac's name)
- **URL:** `ws://<host>:8765`, or `wss://<host>:8766` after scanning the Mac's QR code
- **Transport security:** TLS with a pinned certificate on 8766 (see [Security](#security))

## Connection flow

```mermaid
sequenceDiagram
    participant P as Phone panel
    participant A as Mac agent
    P->>A: WebSocket connect
    alt USB (loopback via adb reverse)
        A->>P: hello
    else Wi-Fi
        P->>A: auth {token}
        A->>P: hello  (or error + close)
    end
    loop every 1 s
        A->>P: stats
    end
    P->>A: runAction {id}
    A->>P: actionResult {id, ok}
```

- Loopback connections (`127.0.0.1` / `::1`) are trusted, because only `adb reverse` from a USB-connected phone (or a local process) can reach them.
- Other connections must send `auth` within **10 s**, or the agent sends an `error` and closes.
- The agent only sends `stats` while at least one panel is authenticated: every second, or every 5 s while the Mac is locked or its displays sleep (0.8.0). It reads presence every second all the same, so the panel wakes at once.
- A phone that stops reading gets no new stats once 5 messages wait for it, and is dropped after 30 s.
- The panel closes its connection 5 s after it leaves the screen, and opens it again when it's back (panel 0.8.0).

## Agent → Phone

### `hello`
Sent once after authentication, and again whenever actions are reloaded.

```json
{
  "type": "hello",
  "protocolVersion": 1,
  "hostName": "Mac mini",
  "agentVersion": "0.1.0",
  "actions": [
    { "id": "play-pause", "title": "Play/Pause", "icon": "play" }
  ]
}
```

### `stats`
Sent every second (see above). `gpu`, `thermal` and `power` are omitted if the Mac doesn't report them (Intel Macs have no `thermal` sensors here); any field inside `thermal` and `power` can be missing too. `nowPlaying` and `claude` are omitted when there's nothing to show (or with agents before 0.3.0). `thermal` and `power` were added in agent 0.2.0 without bumping `protocolVersion`: older panels ignore them.

```json
{
  "type": "stats",
  "timestamp": 1764640000000,
  "cpu":     { "total": 12.4, "cores": [20.1, 8.3, 5.0, 4.2] },
  "memory":  { "usedBytes": 9800000000, "totalBytes": 16000000000,
               "compressedBytes": 1200000000, "swapUsedBytes": 0 },
  "gpu":     { "utilization": 7 },
  "network": { "receivedBytesPerSecond": 125000, "sentBytesPerSecond": 9000,
               "localAddress": "192.168.1.20" },
  "disks":   [ { "name": "Macintosh HD", "usedBytes": 150000000000, "totalBytes": 494000000000 } ],
  "thermal": { "socCelsius": 54.9, "ssdCelsius": 43, "state": "nominal" },
  "power":   { "systemWatts": 31.2, "gpuWatts": 0.36 },
  "nowPlaying": { "app": "Music", "title": "Song", "artist": "Artist", "album": "Album",
                  "isPlaying": true, "durationSeconds": 241, "positionSeconds": 63.2 },
  "claude": {
    "sessions": [ { "id": "0804384b", "title": "Continue project", "project": "MacDash",
                    "state": "working", "lastActivity": 1764640000000, "model": "claude-opus-5-5" } ],
    "today": [ { "model": "claude-opus-5-5", "inputTokens": 1064, "outputTokens": 667592,
                 "cacheReadTokens": 92854191, "cacheWriteTokens": 2300000 } ],
    "limits": { "fiveHour": { "usedPercent": 6, "resetsAt": 1796163600000 },
                "week": { "usedPercent": 38, "resetsAt": 1796644800000 }, "readAt": 1796155140000 }
  },
  "tasks": { "today": [ { "id": "685ef831", "title": "Pick a real name", "project": "MacDash",
                          "heading": "General", "deadline": "2026-12-05" } ],
             "inbox": [], "review": [], "todayTotal": 1, "inboxTotal": 0, "reviewTotal": 0 },
  "timeMachine": { "lastBackup": 1764636400, "running": false, "failed": false, "destination": "Backup" },
  "alerts": [ { "id": "disk:Macintosh HD", "kind": "disk", "name": "Macintosh HD", "value": 8.4 } ],
  "presence": { "idleSeconds": 402, "screenLocked": false, "displaysAsleep": false },
  "controls": { "outputs": [ { "id": "BuiltInSpeakerDevice", "name": "Mac mini Speakers" } ],
                "output": "BuiltInSpeakerDevice", "volume": 0.5, "muted": false,
                "microphone": "Scarlett 2i2 4th Gen", "microphoneMuted": false, "keepAwake": false }
}
```

| Field | Source on the Mac |
|---|---|
| `cpu` | `host_processor_info` tick deltas |
| `memory.usedBytes` | `host_statistics64`: app (internal − purgeable) + wired + compressed, like Activity Monitor |
| `memory.swapUsedBytes` | `sysctl vm.swapusage` |
| `gpu.utilization` | IORegistry `IOAccelerator` → `PerformanceStatistics` → `Device Utilization %` |
| `network` | `getifaddrs` byte counters on `en*` interfaces |
| `thermal.socCelsius` | Hottest on-die sensor of the Apple silicon chip (HID event system, sensors named `PMU tdie*`). The names don't say which sensor is CPU or GPU, so only the chip is reported |
| `thermal.ssdCelsius` | HID sensor `NAND CH0 temp` |
| `thermal.state` | `ProcessInfo.thermalState`: `nominal`, `fair`, `serious`, `critical` |
| `power.systemWatts` | SMC key `PSTR`: the whole Mac's DC input |
| `power.gpuWatts` | IOReport `Energy Model` → `GPU Energy`, as a delta between samples (missing in the first one). The CPU counters in that group read 0 on M4, so CPU power isn't sent |
| `nowPlaying` | Music or Spotify over Apple Events (one consent prompt per player), only while that player runs, every 2 s while a panel is connected. A playing player wins over a paused one. `artworkURL` comes from Spotify only. macOS 15.4+ doesn't let apps read the system-wide Now Playing, so browser video isn't covered |
| `claude` | Claude Code session logs, `~/.claude/projects/*/*.jsonl` and their subagents' (`<session>/subagents/*.jsonl`, tokens only, 0.8.0), read incrementally every 5 s while a panel is connected. `sessions`: active in the last 30 min, at most 8; `state` is `waiting` when Claude's last reply ended its turn, else `working`. `today`: tokens since local midnight per model, each reply counted once. `limits` (added after 0.3.0, older panels ignore it): the plan's 5-hour and weekly limits from `~/.claude/slipway/limits.json`, which Slipway's status line command rewrites each time Claude Code refreshes its status line; omitted when the file is missing. `usedPercent` is 0–100; past `resetsAt` the panel shows the window as started over. Prompts and replies never leave the Mac |
| `gemini` | Gemini / Antigravity state under `~/.gemini/antigravity-cli/` and `~/.gemini/antigravity/`, read every 5 s while a panel is connected. `sessions`: top-level conversations from `conversation_summaries.db` active in the last 30 min (or currently running), at most 8, enriched with the latest model from `brain/<id>/.system_generated/logs/transcript.jsonl`; `state` is `working` while running or not idle, else `waiting`. `today`: tokens since local midnight per model from all transcripts (`PLANNER_RESPONSE` steps, counted once per `step_index`). `limits`: account quota groups (e.g., Gemini Models, Claude and GPT models) with 5-hour and weekly windows from `agy usage --json`, refreshed every 60 s while a panel is connected (10 min while nobody is at the Mac). Omitted when neither folder exists. Prompts and replies never leave the Mac |
| `tasks` (0.5.0) | Slipway's Now (`today`), In Review (`review`, 0.8.0) and Inbox, at most 30 of each, from `slipway tasks list --horizon now`, `--status in-review` and `--inbox` every 20 s while a panel is connected (5 min while nobody is at the Mac), and again right after the phone completes or reopens a task. `problem` (English) replaces the lists when they can't be read: `Slipway isn't installed` (no `slipway` in `~/.local/bin`, `/opt/homebrew/bin` or `/usr/local/bin`), `Slipway isn't open` (the command would open it, so the agent doesn't call it), `Slipway didn't answer`, or the command's own error. Agents before 0.8.0 read Thimble, Slipway's first name. Omitted until the first read |
| `alerts` (0.8.0) | What needs a look now; an alert stays in the list as long as it's true. `heat` (`thermal.state` serious or critical, until a minute after it ends; `value` °C), `disk` (under 10% free, until 12%; `value` percent free; never a read-only disk or the Time Machine destination), `swap` (2 GB more in 10 minutes; `value` bytes), `backup` (the last one failed). `id` is stable; `name` is the disk's |
| `presence` (0.5.0) | `CGEventSource` seconds since the last input event, `CGSessionCopyCurrentDictionary` (screen locked), `CGDisplayIsAsleep` on the main display. The panel rests its screen when nobody is at the Mac |
| `timeMachine` (0.7.0) | `/Library/Preferences/com.apple.TimeMachine.plist`: the destination with the newest `SnapshotDates` gives `lastBackup` (unix **seconds**), `LastKnownVolumeName` gives `destination`, and `RESULT` ≠ 0 sets `failed`. `tmutil status -X` gives `running` and `progress` (0–1; left out while unknown). The whole field is left out when Time Machine isn't set up (and by older agents). Refreshed at most every 30 s |
| `controls` (0.5.0) | Core Audio: visible devices with output streams, the default output, its virtual main volume (0–1) and mute, the default input's name and whether it's muted (mute switch, or level 0 for microphones without one). `volume`, `muted`, `microphone` and `microphoneMuted` are left out when the device doesn't have them. `keepAwake`: whether the agent holds a PreventUserIdleSystemSleep assertion |
| `disks` | Local, browsable volumes; free = "available for important usage" (Finder's number). Refreshed every ~10 s |

### `actionResult`
```json
{ "type": "actionResult", "id": "screenshot", "ok": false, "message": "Accessibility permission needed" }
```

### `details` (agent 0.8.0)
```json
{ "type": "details", "metric": "cpu", "times": [1764640000000, 1764640010000], "series": [[12.4, 15.0]],
  "processes": [ { "id": 4874, "name": "java", "value": 83.9, "canQuit": true } ] }
```

The last hour of one metric, in 10-second averages, and the 5 processes that use it most (`/usr/bin/top`). `series` has one line, or two for `network` (down, up). Points only exist for the time a panel was connected. `value` is percent of a core for `cpu`, bytes for `memory`, energy impact for `power`; `gpu` and `network` have no `processes`, as macOS doesn't split them. `canQuit` is false for macOS's own processes and other users'.

### `error`
```json
{ "type": "error", "message": "Wrong pairing token" }
```

## Phone → Agent

### `auth`
```json
{ "type": "auth", "token": "K7QX4M" }
```

### `runAction`
```json
{ "type": "runAction", "id": "play-pause" }
```

The phone only ever sends an **action ID**. What the action does is defined in `actions.json` on the Mac, so a compromised phone can't run arbitrary commands.

### `reorderActions` (agent 0.4.0)
```json
{ "type": "reorderActions", "ids": ["next", "play-pause", "previous"] }
```

Sent when a button is held and dragged to a new place. `ids` must be exactly the current action IDs in a new order: the phone can move buttons, never add, remove or change one. The agent saves the order to `actions.json` and sends `hello` to every phone. If the IDs don't match (the list changed on the Mac meanwhile), it answers `error` "Couldn't move the button" and sends `hello` with its own order. Agents before 0.4.0 answer "Unknown message type: reorderActions".

### `focusSession` (agent 0.5.0)
```json
{ "type": "focusSession", "id": "0804384b" }
```

Brings forward the terminal tab of a session the agent listed in `claude.sessions` or `gemini.sessions`. Claude Code puts the session's title in the terminal's title, so the agent finds the tab by its title through Accessibility (the chosen terminal first, then any other known one that's open). Failures answer `actionResult` with id `session:<id>`: `Accessibility permission needed`, `That session is gone`, or `No terminal tab shows this session` (the terminal still comes forward). Success sends nothing; the Mac coming forward is the answer.

### `completeTask` / `reopenTask` (agent 0.5.0)
```json
{ "type": "completeTask", "id": "685ef831" }
```

Completes a task from `tasks.today` or `tasks.inbox` with `slipway tasks complete`; `reopenTask` undoes it, and only for tasks this agent completed in the last 10 minutes. The phone can't touch any other task. Both answer `actionResult` with id `task:<id>` (`That task is gone` when the id isn't allowed), and every phone gets fresh `tasks` in the next stats.

### `panel` (agent 0.8.0)
```json
{ "type": "panel", "name": "Pixel 7 Pro" }
```

The phone's name, sent after the first `hello`; the agent shows it in its menu. Older agents answer "Unknown message type", so the panel sends this and the next two only to agents from 0.8.0.

### `details` / `quitProcess` (agent 0.8.0)
```json
{ "type": "details", "name": "cpu" }
{ "type": "quitProcess", "id": "4874" }
```

`details` (`cpu`, `memory`, `gpu`, `power`, `network`) answers once; the panel asks again every 3 s while the view is open. `quitProcess` asks a process to quit (never forces it), only if the agent listed it with `canQuit` and the same program still has that number. It answers `actionResult` with id `quit:<id>`.

### `control` (agent 0.5.0)
```json
{ "type": "control", "name": "volume", "level": 0.42 }
```

| `name` | Field | Does |
|---|---|---|
| `output` | `device`: an id from `controls.outputs` | Makes it the sound output |
| `volume` | `level`: 0–1 | Sets the output's volume (and unmutes when above 0) |
| `mute` | `on` | Mutes or unmutes the output |
| `microphone` | `on` | Mutes or unmutes the input; without a mute switch, sets its level to 0 and back |
| `keepAwake` | `on` | Holds or releases a "prevent idle sleep" assertion (released when the agent quits) |
| `lockScreen` | | Control-Command-Q (needs Accessibility) |
| `sleepDisplays` | | `pmset displaysleepnow` |
| `mediaPlayPause` | | Media Play/Pause key (needs Accessibility) |
| `mediaPrevious` | | Media Previous key (needs Accessibility) |
| `mediaNext` | | Media Next key (needs Accessibility) |

Success shows in the next `stats`; only a failure answers, as `actionResult` with id `control:<name>`.

## Actions file

`~/Library/Application Support/MacDash/actions.json` (created with defaults on first launch). Edit it in the agent's **Actions** window (menu bar › Edit Actions…), which saves every change and updates the phone at once. Changes made to the file by hand are read when that window opens.

```json
[
  { "id": "terminal", "title": "Terminal", "icon": "terminal", "kind": "terminal", "value": "" },
  { "id": "github", "title": "GitHub", "icon": "web", "kind": "openURL", "value": "https://github.com" },
  { "id": "focus", "title": "Focus", "icon": "app", "kind": "shortcut", "value": "Turn On Focus" },
  { "id": "screenshot", "title": "Screenshot", "icon": "screenshot", "kind": "keys", "value": "f13" },
  { "id": "play-pause", "title": "Play/Pause", "icon": "play", "kind": "media", "value": "playPause" },
  { "id": "display-off", "title": "Display Off", "icon": "monitor", "kind": "shell", "value": "pmset displaysleepnow" }
]
```

| `kind` | `value` |
|---|---|
| `openApp` | Bundle ID (`com.apple.Terminal`) or absolute `.app` path |
| `openURL` | Any URL, including app schemes (`obsidian://…`) |
| `shortcut` | Name of a Shortcuts.app shortcut |
| `keys` | Combo like `cmd+shift+4`, `ctrl+up`, `f5`, `f13` (F13–F20; `printscreen` = F13). Modifiers: `cmd`, `shift`, `alt`/`opt`, `ctrl`, `fn` |
| `media` | `playPause`, `next`, `previous`, `volumeUp`, `volumeDown`, `mute` |
| `shell` | Command run with `/bin/zsh -lc` |
| `terminal` | Ignored: opens the terminal chosen in the menu bar (Ghostty, Terminal, iTerm2, Warp, WezTerm, kitty, Alacritty, Rio, Hyper; only installed ones are listed) |

`keys` and `media` need **Accessibility** permission for the agent.

### Icon hints
`play`, `next`, `previous`, `volumeUp`, `volumeDown`, `mute`, `terminal`, `monitor`, `screenshot`, `windows`, `lock`, `web`, `app`. Anything else shows a generic touch icon.

## Security

- **USB:** trusted (loopback only).
- **Wi-Fi:** 6-character pairing code, shown in the menu bar, stored in the agent's UserDefaults. Typed by hand, it connects over plain `ws://`: traffic is **not encrypted**, so on an untrusted network scan the QR code or stick to USB. The phone keeps the code encrypted with the Android Keystore (panel 0.8.0).
- **Encrypted Wi-Fi:** the menu bar's QR code carries the address, the code and the SHA-256 of the agent's self-signed certificate; the phone then uses `wss://` on 8766 and accepts only that certificate.
