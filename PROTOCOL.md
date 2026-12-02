# MacDash protocol (v1)

JSON text frames over a WebSocket. The Mac agent is the server; the phone panel is the client.

- **Port:** `8765` (TCP)
- **Bonjour:** `_macdash._tcp` (service name = the Mac's name)
- **URL:** `ws://<host>:8765`
- **Transport security:** none yet (see [Security](#security))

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
- The agent only sends `stats` while at least one panel is authenticated.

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
Sent every second. `gpu`, `thermal` and `power` are omitted if the Mac doesn't report them (Intel Macs have no `thermal` sensors here); any field inside `thermal` and `power` can be missing too. `thermal` and `power` were added in agent 0.2.0 without bumping `protocolVersion`: older panels ignore them.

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
  "power":   { "systemWatts": 31.2, "gpuWatts": 0.36 }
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
| `disks` | Local, browsable volumes; free = "available for important usage" (Finder's number). Refreshed every ~10 s |

### `actionResult`
```json
{ "type": "actionResult", "id": "screenshot", "ok": false, "message": "Accessibility permission needed" }
```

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

## Actions file

`~/Library/Application Support/MacDash/actions.json` (created with defaults on first launch). After editing, choose **Reload Actions** in the menu bar.

```json
[
  { "id": "terminal", "title": "Terminal", "icon": "terminal", "kind": "openApp", "value": "com.apple.Terminal" },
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

`keys` and `media` need **Accessibility** permission for the agent.

### Icon hints
`play`, `next`, `previous`, `volumeUp`, `volumeDown`, `mute`, `terminal`, `monitor`, `screenshot`, `windows`, `lock`, `web`, `app`. Anything else shows a generic touch icon.

## Security

- **USB:** trusted (loopback only).
- **Wi-Fi:** 6-character pairing code, shown in the menu bar, stored in the agent's UserDefaults. Traffic is **not encrypted** in v1, so on an untrusted network stick to USB.
- **Planned:** TLS with a self-signed certificate pinned at pairing time (QR code), like PhoneBox.
