#!/usr/bin/env bash
# Build and launch a signed debug bundle without installing or publishing it.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
export SWIFT_EXEC_MANIFEST="${SWIFT_EXEC_MANIFEST:-$ROOT/scripts/swiftc-manifest}"
export SDKROOT="${SDKROOT:-$(bash "$ROOT/scripts/select-sdk.sh")}"
swift build
BIN="$(swift build --show-bin-path)"
APP="$ROOT/.build/dev/FluxBar.app"
# Stop an earlier dev session before replacing its binaries. Leave installed copies alone.
if pgrep -f "^$APP/Contents/MacOS/FluxBar" >/dev/null; then
  pkill -TERM -f "^$APP/Contents/MacOS/FluxBar" || true
  for _ in {1..30}; do pgrep -f "^$APP/Contents/MacOS/FluxBar" >/dev/null || break; sleep 0.1; done
fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
for TOOL in FluxBar flux clip com.fluxbar.powerd; do cp "$BIN/$TOOL" "$APP/Contents/MacOS/$TOOL"; done
for RESOURCE in "$BIN/"*.bundle; do
  [ -d "$RESOURCE" ] || continue
  ditto "$RESOURCE" "$APP/Contents/Resources/$(basename "$RESOURCE")"
done
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' Sources/ClipCore/FluxBarInfo.swift)"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.fluxbar.FluxBar</string>
<key>CFBundleName</key><string>FluxBar</string>
<key>CFBundleDisplayName</key><string>FluxBar Dev</string>
<key>CFBundleExecutable</key><string>FluxBar</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>0</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP"
ARGS=(--control-center --development)
if [ -n "${FLUXBAR_CAPTURE_DIR:-}" ]; then ARGS+=(--snapshot-dir "$FLUXBAR_CAPTURE_DIR"); fi
open -n "$APP" --args "${ARGS[@]}"
printf '\nDevelopment app: %s\nCLI: %s/flux\n' "$APP" "$BIN"
