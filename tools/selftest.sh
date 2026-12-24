#!/bin/zsh
# Runs the app's self-test on sample data: Dock icon and menus, updates, release notes, Help.
# Needs a build: scripts/build-agent-app.sh
# Usage: tools/selftest.sh        APP_LANGUAGE=fr tools/selftest.sh
set -u
root=${0:A:h:h}
rm -rf /tmp/MacDash-test
mkdir -p /tmp/MacDash-test
APP_STORE=/tmp/MacDash-test/test.store "$root/build/MacDash.app/Contents/MacOS/MacDashAgent" \
  --selftest -AppleLanguages "(${APP_LANGUAGE:-en})"
