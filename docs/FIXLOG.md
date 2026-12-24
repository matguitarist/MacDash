# Fix log

## 2026-12-24 Now Playing would have stopped in the notarized app

Symptom (caught before release): under the hardened runtime, which notarization needs, macOS refuses the Apple Events that ask Music and Spotify what is playing.
Cause: local builds were signed without the hardened runtime, so nothing showed it.
Fix: `MacDash.entitlements` has `com.apple.security.automation.apple-events`, and `build-agent-app.sh` signs with the hardened runtime too.
Rule: Sign local builds with the hardened runtime, so what notarization forbids breaks here first.

## 2026-12-24 Tasks page gone and Claude limits stuck since the rename to Slipway

Symptom: the panel's tasks page disappeared, and Claude's plan limits stopped at their December 21 values.
Cause: Thimble became Slipway. The agent still ran `thimble` (now a dangling link) and read `~/.claude/thimble/limits.json`, which nothing writes anymore. "Isn't installed" hides the page by design, so nothing looked broken.
Fix: `SlipwayCLI` runs `slipway` with its new options, and the limits come from `~/.claude/slipway/limits.json`. A closed Slipway keeps the page and says to open it.
Rule: When an app is renamed, search every other repo for its command, bundle id and folders. A page that hides itself when its source is missing hides that breakage too.

## 2026-12-24 One phone held three connections and chimed three times

Symptom: one Pixel had three connections to the agent, each with its own stats stream and chime.
Cause: `MainActivity` had the standard launch mode. The app was first opened with `adb am start`, so each tap on its icon stacked another window, and each window's view model kept its own connection.
Fix: `singleTask`, and the panel closes its connection 5 s after it leaves the screen.
Rule: An app with one window and a connection is `singleTask`, and lets go of the connection in `onStop`.

## 2026-12-24 A refused connection could leave the panel stuck

Symptom (found by reading the code): a socket that failed at once could leave the panel on "Connecting" with no retry.
Cause: callbacks were compared with `socket`, which is only set after `newWebSocket` returns, and OkHttp can call back before that.
Fix: the listener is remembered before the socket is made, and callbacks compare listeners.
Rule: Set what a callback checks before starting the work that calls it back.

## 2026-12-24 A command with a lot of error output never ended

Symptom (found by reading the code): an action whose command writes more than 64 KB to stderr hung.
Cause: the pipe was read only after the process ended, and the process waited for room in the pipe.
Fix: commands run through ProcessKit, which reads while they run. `ActionSafetyTests` covers 200 KB.
Rule: Never wait for a process before draining its pipes; use ProcessKit.

## 2026-12-24 A typo in actions.json could erase every button

Symptom (found by reading the code): with an unreadable `actions.json`, moving a button on the phone replaced the file with the default buttons.
Cause: a failed read fell back to the defaults, and the next save wrote them over the file.
Fix: a failed read keeps the buttons in use, and the unreadable file is copied to `actions-unreadable.json` before anything replaces it.
Rule: After a failed read, never write over the file without keeping a copy.

## 2026-12-11 Scanning a QR code crashed the release panel

Symptom: tapping Scan QR on the Connect screen closed MacDash immediately (`NullPointerException: Attempt to invoke virtual method 'java.lang.Class java.lang.Object.getClass()' on a null object reference` in `zzny.<init>`). At launch, `ComponentDiscovery` logged `NoSuchMethodException: com.google.mlkit.common.internal.CommonComponentRegistrar.<init> []` and `VisionCommonRegistrar.<init> []`.
Cause: `firebase-components:16.1.0` (pulled in by `play-services-code-scanner:16.1.0`) ships `-keep class * implements com.google.firebase.components.ComponentRegistrar` with no member clause. Under R8 full mode, keeping a class without `{ <init>(); }` still strips its no-arg constructor, so `MlKitInitProvider` never registers `SharedPrefManager` and `GmsBarcodeScanning.getClient` passes `null` into `zzny`.
Fix: added `-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }` in `panel/app/proguard-rules.pro` and guarded it with `ProguardRulesTest`.
Rule: In R8 full mode, any library whose consumer rules use `-keep class ...` without `{ <init>(); }` for reflective instantiation needs an explicit `<init>();` keep rule in the app's `proguard-rules.pro`.

## 2026-12-02 Jumping to a Claude session switched back to the old tab

Symptom: tapping a session on the phone pressed the right Ghostty tab, yet the tab that was showing stayed in front.
Cause: with native macOS tabs each tab is a window of its own. `SessionFocus` pressed the tab button, then raised the window it had read the tab bar from, which is the tab that was showing, so macOS switched back to it.
Fix: after the press, read the windows again and raise the one whose title shows the session (tab buttons are searched before window titles, since background tabs are listed as windows too).
Rule: After switching tabs through Accessibility, read the windows again before raising one: the window you held is the tab you left.

## 2026-12-02 Mission Control button only pressed Up

Symptom: the phone's Mission Control button (`ctrl+up`) didn't open Mission Control; the front app got an Up arrow instead.
Cause: macOS stores the Mission Control shortcut as Control + Up with the Fn flag, which a real arrow key always carries (with Numeric Pad). The agent posted the arrow with Control only, so the shortcut didn't match.
Fix: `KeyCodes.event(for:)` adds `.maskSecondaryFn` and `.maskNumericPad` to arrow keys, as it already added Fn to F-keys.
Rule: A synthetic key event carries the same flags a real keyboard sends for that key (Fn on arrows and F-keys, Numeric Pad on arrows), not just the modifiers the user named.
