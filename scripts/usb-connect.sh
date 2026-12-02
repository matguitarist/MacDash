#!/usr/bin/env bash
# Forwards the phone's localhost:8765 to the Mac's port 8765 over USB,
# so the panel can use "USB mode" without Wi-Fi or a pairing code.
# Re-run after replugging the phone or restarting adb.

set -euo pipefail

port="${1:-8765}"

if ! command -v adb >/dev/null 2>&1; then
    echo "adb not found. Install it with: brew install android-platform-tools" >&2
    exit 1
fi

adb wait-for-device
adb reverse "tcp:$port" "tcp:$port"
echo "✓ Phone localhost:$port → Mac localhost:$port"
adb reverse --list
