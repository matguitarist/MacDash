#!/usr/bin/env bash
# Builds the agent in release mode and wraps it in a proper .app bundle
# (menu bar only, Bonjour declared, signed with Developer ID when this Mac has it) in ./build/.
# --install also copies it to /Applications and starts it from there.
#
# Why a bundle? Accessibility permission and Local Network prompts attach to
# an app identity. With `swift run` they attach to your terminal instead.

set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
project_root="$(dirname "$script_dir")"
agent_dir="$project_root/agent"
build_dir="$project_root/build"
app_name="MacDash Agent"
app_bundle="$build_dir/$app_name.app"
bundle_id="com.matguitarist.macdash.agent"

echo "→ Building release binary"
swift build --package-path "$agent_dir" -c release

binary_path="$(swift build --package-path "$agent_dir" -c release --show-bin-path)/MacDashAgent"

echo "→ Assembling $app_bundle"
rm -rf "$app_bundle"
mkdir -p "$app_bundle/Contents/MacOS"
cp "$binary_path" "$app_bundle/Contents/MacOS/MacDashAgent"

cat > "$app_bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key> <string>en</string>
    <key>CFBundleLocalizations</key>
    <array><string>en</string><string>fr</string></array>
    <key>CFBundleIconName</key>      <string>AppIcon</string>
    <key>CFBundleIconFile</key>      <string>AppIcon</string>
    <key>CFBundleName</key>            <string>$app_name</string>
    <key>CFBundleIdentifier</key>      <string>$bundle_id</string>
    <key>CFBundleExecutable</key>      <string>MacDashAgent</string>
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>CFBundleShortVersionString</key> <string>0.6.0</string>
    <key>CFBundleVersion</key>         <string>1</string>
    <key>LSMinimumSystemVersion</key>  <string>15.0</string>
    <key>LSUIElement</key>             <true/>
    <key>NSLocalNetworkUsageDescription</key>
    <string>MacDash lets your phone panel connect to this Mac over Wi-Fi.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>MacDash shows what Music or Spotify is playing on your phone panel.</string>
    <key>NSBonjourServices</key>
    <array><string>_macdash._tcp</string></array>
</dict>
</plist>
PLIST

echo "→ Compiling strings (English, French)"
mkdir -p "$app_bundle/Contents/Resources"
xcrun xcstringstool compile "$agent_dir/Localization/Localizable.xcstrings" \
    --output-directory "$app_bundle/Contents/Resources"
mkdir -p "$app_bundle/Contents/Resources/en.lproj" "$app_bundle/Contents/Resources/fr.lproj"
cp "$agent_dir/Localization/fr.lproj/InfoPlist.strings" "$app_bundle/Contents/Resources/fr.lproj/"

echo "→ Icon"
# Icon/AppIcon.icon -> Resources/Assets.car + AppIcon.icns, rebuilt when it changed.
car="$project_root/Resources/Assets.car"
if [[ ! -f "$car" || -n "$(find "$project_root/Icon/AppIcon.icon" -newer "$car" | head -1)" ]]; then
    "$project_root/tools/make_icon.sh"
fi
cp -X "$car" "$project_root/Resources/AppIcon.icns" "$app_bundle/Contents/Resources/"

# Developer ID keeps the app's identity the same from one build to the next, so
# macOS keeps its Accessibility permission. An ad-hoc signature is new every
# build, and the permission has to be granted again each time.
# SIGN_IDENTITY overrides the choice ("-" for ad-hoc).
identity="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)}"
if [[ -n "$identity" && "$identity" != "-" ]]; then
    echo "→ Signing with $identity"
    codesign --force --sign "$identity" "$app_bundle"
else
    echo "→ No Developer ID certificate: ad-hoc signing (Accessibility must be granted again after each build)"
    codesign --force --sign - "$app_bundle"
fi

echo "✓ Done: $app_bundle"

if [[ "${1:-}" == "--install" ]]; then
    installed="/Applications/$app_name.app"
    echo "→ Installing $installed"
    pkill -f "$app_name.app/Contents/MacOS/MacDashAgent" || true
    sleep 1
    rm -rf "$installed"
    ditto "$app_bundle" "$installed"
    open "$installed"
    echo "✓ Running from $installed"
else
    echo "  Run it with: open \"$app_bundle\""
    echo "  Or install it in /Applications: $0 --install"
fi
