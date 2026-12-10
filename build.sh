#!/bin/bash
# Builds Faaa.app: a menu bar app that plays Faaa.wav when you press your chosen key.
#   ./build.sh           build Faaa.app + Faaa.zip (shareable) here
#   ./build.sh install   build, then move Faaa.app into /Applications and relaunch it
set -euo pipefail
cd "$(dirname "$0")"

SOUND="${SOUND:-sounds/Faaa.wav}"
APP=Faaa.app
MIN_MACOS=14.0

rm -rf "$APP" Faaa.zip
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Universal binary (Apple Silicon + Intel) that runs on macOS 14+, not just this Mac's OS.
BUILD=$(mktemp -d)
trap 'rm -rf "$BUILD"' EXIT
for arch in arm64 x86_64; do
  swiftc -O main.swift -o "$BUILD/Faaa-$arch" -target "$arch-apple-macos$MIN_MACOS" \
    -framework Cocoa -framework Carbon -framework AVFoundation -framework ServiceManagement
done
lipo -create "$BUILD"/Faaa-* -output "$APP/Contents/MacOS/Faaa"

cp "$SOUND" "$APP/Contents/Resources/Faaa.wav"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Faaa</string>
  <key>CFBundleIdentifier</key><string>com.galmoussan.faaa</string>
  <key>CFBundleExecutable</key><string>Faaa</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
ditto -c -k --keepParent "$APP" Faaa.zip
echo "Built $APP and Faaa.zip"

if [[ "${1:-}" == "install" ]]; then
  pkill -x Faaa || true
  while pgrep -x Faaa >/dev/null; do sleep 0.1; done
  rm -rf "/Applications/$APP"
  mv "$APP" "/Applications/$APP"   # move, so there's only one Faaa.app on the Mac
  open "/Applications/$APP"
  echo "Installed /Applications/$APP"
fi
