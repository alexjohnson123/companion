#!/bin/bash
# Builds Companion.app without xcodebuild.
#
# Exists because xcodebuild is broken on this machine (IDESimulatorFoundation
# fails to dlopen against stale system frameworks). The Command Line Tools ship
# a working copy of the same Swift toolchain, so this assembles the bundle by
# hand: compile every source, write an Info.plist, copy the pet art into
# Resources, and ad-hoc sign the result.
#
# Prefer `xcodebuild build -project Companion.xcodeproj -scheme Companion`
# once `sudo xcodebuild -runFirstLaunch` has repaired Xcode. Delete this script
# at that point — it duplicates what project.yml already describes.

set -euo pipefail

cd "$(dirname "$0")/.."

export DEVELOPER_DIR=/Library/Developer/CommandLineTools
SDK="$(xcrun --show-sdk-path --sdk macosx)"
OUT="build/local"
APP="$OUT/Companion.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> Compiling"
# shellcheck disable=SC2046
xcrun swiftc \
    -sdk "$SDK" \
    -target arm64-apple-macos26.0 \
    -swift-version 6 \
    -O \
    -o "$APP/Contents/MacOS/Companion" \
    $(find Companion -name '*.swift')

echo "==> Bundling resources"
# Xcode flattens the group into Contents/Resources, and the app looks its art
# up by bare name, so the directory structure must not survive the copy.
find Companion/Resources -name '*.png' -exec cp {} "$APP/Contents/Resources/" \;

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Companion</string>
    <key>CFBundleIdentifier</key><string>com.companion.Companion</string>
    <key>CFBundleName</key><string>Companion</string>
    <key>CFBundleDisplayName</key><string>Companion</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

echo "==> Signing (ad-hoc)"
codesign --force --sign - "$APP" >/dev/null 2>&1

echo "Built $APP"
echo "Run it with: open $APP"
