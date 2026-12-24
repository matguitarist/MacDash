#!/bin/zsh
# Snapshots of Settings, the menu bar panel, Actions, Help and What's New in light and dark, with sample data.
# Needs a build: scripts/build-agent-app.sh
# Usage: tools/snap.sh            all of them, in English
#        APP_LANGUAGE=fr APP_SNAPSHOT_PAGES=settings,help-start tools/snap.sh
set -u
root=${0:A:h:h}
rm -rf ~/Library/Saved\ Application\ State/com.matguitarist.macdash.agent.savedState /tmp/MacDash-test
mkdir -p /tmp/MacDash-test
APP_STORE=/tmp/MacDash-test/test.store APP_SNAPSHOT=${SHOTS:-/tmp/MacDash-shots} \
  "$root/build/MacDash.app/Contents/MacOS/MacDashAgent" -AppleLanguages "(${APP_LANGUAGE:-en})"
