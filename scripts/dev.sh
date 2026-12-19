#!/usr/bin/env bash
# Build and launch a signed debug bundle without installing or publishing it.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
export SWIFT_EXEC_MANIFEST="${SWIFT_EXEC_MANIFEST:-$ROOT/scripts/swiftc-manifest}"
export SDKROOT="${SDKROOT:-$(bash "$ROOT/scripts/select-sdk.sh")}"
swift build
BIN="$(swift build --show-bin-path)"
APP="$ROOT/.build/dev/Auvylet.app"
# Stop an earlier dev session before replacing its binaries. Leave installed copies alone.
for DEV_APP in "$ROOT/.build/dev/FluxBar.app" "$APP"; do
  for PROC in Auvylet FluxBar; do
    if pgrep -f "^$DEV_APP/Contents/MacOS/$PROC" >/dev/null; then
      pkill -TERM -f "^$DEV_APP/Contents/MacOS/$PROC" || true
      for _ in {1..30}; do pgrep -f "^$DEV_APP/Contents/MacOS/$PROC" >/dev/null || break; sleep 0.1; done
    fi
  done
done
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
for TOOL in Auvylet auvylet-cli clip com.fluxbar.powerd auvylet-browser-host; do cp "$BIN/$TOOL" "$APP/Contents/MacOS/$TOOL"; done
for RESOURCE in "$BIN/"*.bundle; do
  [ -d "$RESOURCE" ] || continue
  ditto "$RESOURCE" "$APP/Contents/Resources/$(basename "$RESOURCE")"
done
if [ -d Resources/BrowserMedia ]; then
  ditto Resources/BrowserMedia "$APP/Contents/Resources/BrowserMedia"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' Sources/ClipCore/AuvyletInfo.swift)"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.fluxbar.FluxBar</string>
<key>CFBundleName</key><string>Auvylet</string>
<key>CFBundleDisplayName</key><string>Auvylet Dev</string>
<key>CFBundleExecutable</key><string>Auvylet</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>0</string>
<key>NSAppleEventsUsageDescription</key><string>Auvylet controls media playback and saves your scratchpad to Apple Notes when you enable those features.</string>
<key>NSCalendarsUsageDescription</key><string>Auvylet displays upcoming calendar events and meeting links in the notch.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Auvylet reads your calendars to display upcoming events and meeting links in the notch.</string>
<key>NSRemindersUsageDescription</key><string>Auvylet reads due reminders to display them in the notch.</string>
<key>NSRemindersFullAccessUsageDescription</key><string>Auvylet reads due reminders to display them in the notch.</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>CFBundleURLTypes</key><array><dict>
  <key>CFBundleURLName</key><string>com.fluxbar.FluxBar.url</string>
  <key>CFBundleURLSchemes</key><array><string>auvylet</string><string>notchall</string></array>
</dict></array>
</dict></plist>
PLIST
codesign --force --deep --sign - --entitlements "$ROOT/Resources/Auvylet.entitlements" "$APP"
ARGS=(--preview --development)
if [ -n "${FLUXBAR_CAPTURE_DIR:-}" ]; then ARGS+=(--snapshot-dir "$FLUXBAR_CAPTURE_DIR"); fi
if [ -n "${FLUXBAR_NOTCH_CAPTURE_DIR:-}" ]; then ARGS+=(--notch-snapshot-dir "$FLUXBAR_NOTCH_CAPTURE_DIR"); fi
open -n "$APP" --args "${ARGS[@]}"
printf '\nDevelopment app: %s\nCLI: %s/auvylet-cli\n' "$APP" "$BIN"
