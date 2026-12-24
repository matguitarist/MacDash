#!/usr/bin/env bash
# Builds the Mac app in release mode as build/MacDash.app: Info.plist, strings, icon, release notes,
# Sparkle, signed with Developer ID when this Mac has it.
# --install also copies it to /Applications and starts it from there.
# tools/release.sh builds with it too, then signs again, notarizes and publishes.
#
# Why a bundle? Accessibility permission and Local Network prompts attach to
# an app identity. With `swift run` they attach to your terminal instead.

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
agent_dir="$root/agent"
app="$root/build/MacDash.app"

echo "→ Building release binary"
swift build --package-path "$agent_dir" -c release
bin_dir="$(swift build --package-path "$agent_dir" -c release --show-bin-path)"

echo "→ Assembling $app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$bin_dir/MacDashAgent" "$app/Contents/MacOS/MacDashAgent"
# The build number is the minute it was built: Sparkle compares it, so it has to go up.
sed "s/__BUILD__/$(date +%Y%m%d%H%M)/" "$root/Info.plist.in" > "$app/Contents/Info.plist"
# The kits' strings: without them the app stops at launch.
find "$bin_dir" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$app/Contents/Resources/" \;
ditto "$bin_dir/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"

echo "→ Compiling strings (English, French)"
xcrun xcstringstool compile "$agent_dir/Localization/Localizable.xcstrings" \
    --output-directory "$app/Contents/Resources"
mkdir -p "$app/Contents/Resources/en.lproj" "$app/Contents/Resources/fr.lproj"
cp "$agent_dir/Localization/fr.lproj/InfoPlist.strings" "$app/Contents/Resources/fr.lproj/"
# What's New shows release-notes/<version>.md the first time a new version opens.
cp -R "$root/release-notes" "$app/Contents/Resources/"

echo "→ Icon"
# Icon/AppIcon.icon -> Resources/Assets.car + AppIcon.icns, rebuilt when it changed.
car="$root/Resources/Assets.car"
if [[ ! -f "$car" || -n "$(find "$root/Icon/AppIcon.icon" -newer "$car" | head -1)" ]]; then
    "$root/tools/make_icon.sh"
fi
cp -X "$car" "$root/Resources/AppIcon.icns" "$app/Contents/Resources/"
xattr -cr "$app"

# Developer ID keeps the app's identity the same from one build to the next, so
# macOS keeps its Accessibility permission. An ad-hoc signature is new every
# build, and the permission has to be granted again each time.
# SIGN_IDENTITY overrides the choice ("-" for ad-hoc).
identity="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/"Developer ID Application/ {print $2; exit}')}"
runtime=(--options runtime)   # the same rules as the notarized app, so a missing permission shows up here
if [[ -z "$identity" || "$identity" == "-" ]]; then
    echo "→ No Developer ID certificate: ad-hoc signing (Accessibility must be granted again after each build)"
    identity="-"
    runtime=(--options 0)     # an ad-hoc app under the hardened runtime can't load Sparkle
else
    echo "→ Signing with Developer ID"
fi
codesign --force --deep "${runtime[@]}" --sign "$identity" "$app/Contents/Frameworks/Sparkle.framework"
codesign --force "${runtime[@]}" --entitlements "$root/MacDash.entitlements" --sign "$identity" "$app"

echo "✓ Done: $app"

if [[ "${1:-}" == "--install" ]]; then
    echo "→ Installing /Applications/MacDash.app"
    # It was called "MacDash Agent" before 0.9.0.
    pkill -f "/Applications/MacDash( Agent)?.app/Contents/MacOS/MacDashAgent" || true
    sleep 1
    rm -rf "/Applications/MacDash.app" "/Applications/MacDash Agent.app"
    ditto "$app" "/Applications/MacDash.app"
    open "/Applications/MacDash.app"
    echo "✓ Running from /Applications/MacDash.app"
else
    echo "  Install it in /Applications: $0 --install"
fi
