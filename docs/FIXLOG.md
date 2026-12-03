# Fix log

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
