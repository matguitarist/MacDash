// What Music or Spotify is playing, asked over Apple Events.
//
// macOS 15.4 closed the system-wide Now Playing to other apps, so MacDash asks
// the two players directly. That needs the owner's consent once per player
// (System Settings › Privacy & Security › Automation). Browser video is not
// covered. Players are only asked while they already run: an Apple Event to a
// player that isn't running would launch it.
//
// NSAppleScript belongs on the main thread, so the monitor is main-actor and
// polls every 2 s while a panel is connected; the stats loop reads the last
// answer from a lock-protected box.

import AppKit
import os

nonisolated final class NowPlayingBox: Sendable {
    private let state = OSAllocatedUnfairLock<NowPlayingStats?>(initialState: nil)
    var value: NowPlayingStats? { state.withLock { $0 } }
    func set(_ value: NowPlayingStats?) { state.withLock { $0 = value } }
}

final class NowPlayingMonitor {
    private struct Player {
        let bundleID: String
        let name: String
        let script: NSAppleScript?
    }

    private let box: NowPlayingBox
    private var timer: Timer?

    // Each script returns {state, title, artist, album, duration s, position s, artwork URL}
    // or "" when stopped. Spotify gives its duration in milliseconds.
    private let players: [Player] = [
        Player(bundleID: "com.spotify.client", name: "Spotify", script: NSAppleScript(source: """
            tell application id "com.spotify.client"
                if player state is stopped then return ""
                set t to current track
                return {player state as text, name of t, artist of t, album of t, (duration of t) / 1000, player position, artwork url of t}
            end tell
            """)),
        Player(bundleID: "com.apple.Music", name: "Music", script: NSAppleScript(source: """
            tell application id "com.apple.Music"
                if player state is stopped then return ""
                set t to current track
                return {player state as text, name of t, artist of t, album of t, duration of t, player position, ""}
            end tell
            """)),
    ]

    init(box: NowPlayingBox) {
        self.box = box
    }

    func start() {
        guard timer == nil else { return }
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        box.set(nil)
    }

    private func poll() {
        var paused: NowPlayingStats?
        for player in players where isRunning(player.bundleID) {
            guard let info = ask(player) else { continue }
            if info.isPlaying {
                box.set(info)
                return
            }
            paused = paused ?? info
        }
        box.set(paused)
    }

    private func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    private func ask(_ player: Player) -> NowPlayingStats? {
        var error: NSDictionary?
        guard let result = player.script?.executeAndReturnError(&error), result.numberOfItems >= 6 else {
            return nil
        }
        func text(_ index: Int) -> String { result.atIndex(index)?.stringValue ?? "" }
        func number(_ index: Int) -> Double? { result.atIndex(index).flatMap { Double($0.stringValue ?? "") } }

        let title = text(2)
        guard !title.isEmpty else { return nil }
        let artwork = text(7)
        return NowPlayingStats(app: player.name,
                               title: title,
                               artist: text(3).isEmpty ? nil : text(3),
                               album: text(4).isEmpty ? nil : text(4),
                               isPlaying: text(1) == "playing",
                               durationSeconds: number(5),
                               positionSeconds: number(6),
                               artworkURL: artwork.hasPrefix("https://") ? artwork : nil)
    }
}
