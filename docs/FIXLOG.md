# Fix log

## 2026-12-02 Mission Control button only pressed Up

Symptom: the phone's Mission Control button (`ctrl+up`) didn't open Mission Control; the front app got an Up arrow instead.
Cause: macOS stores the Mission Control shortcut as Control + Up with the Fn flag, which a real arrow key always carries (with Numeric Pad). The agent posted the arrow with Control only, so the shortcut didn't match.
Fix: `KeyCodes.event(for:)` adds `.maskSecondaryFn` and `.maskNumericPad` to arrow keys, as it already added Fn to F-keys.
Rule: A synthetic key event carries the same flags a real keyboard sends for that key (Fn on arrows and F-keys, Numeric Pad on arrows), not just the modifiers the user named.
