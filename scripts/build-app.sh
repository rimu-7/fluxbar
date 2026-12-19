#!/usr/bin/env bash
# Builds dist/Auvylet.app, dist/Auvylet.dmg and Auvylet.zip (for in-app updates).
#
#   scripts/build-app.sh                 # native arch, ad-hoc signed
#   UNIVERSAL=1 scripts/build-app.sh     # arm64 + x86_64 (needs Xcode, used in CI)
#
# Optional, for a smooth Gatekeeper experience with the .dmg:
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE="fluxbar"   # created once with: xcrun notarytool store-credentials fluxbar
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# Direct script invocations use the same local toolchain fixes as Make targets.
export SWIFT_EXEC_MANIFEST="${SWIFT_EXEC_MANIFEST:-$ROOT/scripts/swiftc-manifest}"
if [ -z "${SDKROOT:-}" ]; then
  SDKROOT="$(bash "$ROOT/scripts/select-sdk.sh")"
  export SDKROOT
fi

VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' Sources/ClipCore/AuvyletInfo.swift)"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
BUNDLE_ID="com.fluxbar.FluxBar"
DIST="$ROOT/dist"
APP="$DIST/Auvylet.app"
PRODUCTS=(Auvylet auvylet-cli clip com.fluxbar.powerd auvylet-browser-host)

say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

[ -n "$VERSION" ] || { echo "Could not read version from AuvyletInfo.swift" >&2; exit 1; }

# ---------------------------------------------------------------- build
say "Building Auvylet $VERSION ($BUILD_NUMBER)"
SWIFT_FLAGS=(-c release -Xswiftc -Osize)
if [ "${UNIVERSAL:-0}" = "1" ]; then
  SWIFT_FLAGS+=(--arch arm64 --arch x86_64)
fi
# Build the graph once; separate --product builds can repeatedly rebuild shared
# modules with newer SwiftPM engines. The bundle checks below require every tool.
swift build "${SWIFT_FLAGS[@]}"
BIN="$(swift build "${SWIFT_FLAGS[@]}" --show-bin-path)"

# ---------------------------------------------------------------- bundle
say "Assembling Auvylet.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
for p in "${PRODUCTS[@]}"; do
  cp "$BIN/$p" "$APP/Contents/MacOS/$p"
  strip -x "$APP/Contents/MacOS/$p" 2>/dev/null || true
done
if [ -d Resources/BrowserMedia ]; then
  ditto Resources/BrowserMedia "$APP/Contents/Resources/BrowserMedia"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
for resource in "$BIN/"*.bundle; do
  [ -d "$resource" ] || continue
  ditto "$resource" "$APP/Contents/Resources/$(basename "$resource")"
done
printf 'APPL????' > "$APP/Contents/PkgInfo"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleDisplayName</key><string>Auvylet</string>
  <key>CFBundleExecutable</key><string>Auvylet</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>Auvylet</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSAppleEventsUsageDescription</key><string>Auvylet controls media playback and saves your scratchpad to Apple Notes when you enable those features.</string>
<key>NSCalendarsUsageDescription</key><string>Auvylet displays upcoming calendar events and meeting links in the notch.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Auvylet reads your calendars to display upcoming events and meeting links in the notch.</string>
<key>NSRemindersUsageDescription</key><string>Auvylet reads due reminders to display them in the notch.</string>
<key>NSRemindersFullAccessUsageDescription</key><string>Auvylet reads due reminders to display them in the notch.</string>
<key>LSUIElement</key><true/>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key><string>com.fluxbar.FluxBar.url</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>auvylet</string>
        <string>notchall</string>
      </array>
    </dict>
  </array>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
  <key>NSHumanReadableCopyright</key><string>Auvylet</string>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

# ---------------------------------------------------------------- sign
IDENTITY="${SIGN_IDENTITY:--}"
SIGN_ARGS=(--force --sign "$IDENTITY")
if [ "$IDENTITY" != "-" ]; then
  SIGN_ARGS+=(--options runtime --timestamp)
  say "Signing with $IDENTITY"
else
  say "Ad-hoc signing (set SIGN_IDENTITY for Developer ID)"
fi
# Inner executables first, then the bundle.
for p in auvylet-cli clip com.fluxbar.powerd auvylet-browser-host; do
  IDENTIFIER="com.fluxbar.$p"
  if [ "$p" = com.fluxbar.powerd ]; then IDENTIFIER="$p"; fi
  codesign "${SIGN_ARGS[@]}" --identifier "$IDENTIFIER" "$APP/Contents/MacOS/$p"
done
codesign "${SIGN_ARGS[@]}" --entitlements "$ROOT/Resources/Auvylet.entitlements" "$APP"
codesign --verify --strict "$APP"

# ---------------------------------------------------------------- zip (in-app updates)
say "Creating Auvylet.zip"
rm -f "$DIST/Auvylet.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/Auvylet.zip"

if [ "$IDENTITY" != "-" ] && [ -n "${NOTARY_PROFILE:-}" ]; then
  say "Notarizing app"
  xcrun notarytool submit "$DIST/Auvylet.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  rm -f "$DIST/Auvylet.zip"
  ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/Auvylet.zip"
fi

# ---------------------------------------------------------------- dmg
say "Creating Auvylet.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp Resources/Install.txt "$STAGE/Install Auvylet.txt"
rm -f "$DIST/Auvylet.dmg"
hdiutil create -quiet -volname "Auvylet $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 "$DIST/Auvylet.dmg"
if [ "$IDENTITY" != "-" ]; then
  codesign --force --sign "$IDENTITY" --timestamp "$DIST/Auvylet.dmg"
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    say "Notarizing dmg"
    xcrun notarytool submit "$DIST/Auvylet.dmg" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DIST/Auvylet.dmg"
  fi
fi

# Existing FluxBar clients require the legacy filenames AND bundle root name.
# A copied Auvylet.zip with only a renamed archive would fail those updaters.
say "Creating compatibility assets for existing FluxBar clients"
LEGACY_STAGE="$STAGE/legacy"
mkdir -p "$LEGACY_STAGE"
ditto "$APP" "$LEGACY_STAGE/FluxBar.app"
ln -s /Applications "$LEGACY_STAGE/Applications"
sed 's/Auvylet.app/FluxBar.app/g' Resources/Install.txt > "$LEGACY_STAGE/Install Auvylet.txt"
rm -f "$DIST/FluxBar.zip" "$DIST/FluxBar.dmg"
ditto -c -k --sequesterRsrc --keepParent "$LEGACY_STAGE/FluxBar.app" "$DIST/FluxBar.zip"
hdiutil create -quiet -volname "Auvylet $VERSION" -srcfolder "$LEGACY_STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 "$DIST/FluxBar.dmg"
if [ "$IDENTITY" != "-" ]; then
  codesign --force --sign "$IDENTITY" --timestamp "$DIST/FluxBar.dmg"
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    xcrun notarytool submit "$DIST/FluxBar.dmg" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DIST/FluxBar.dmg"
  fi
fi

# ---------------------------------------------------------------- checksums
( cd "$DIST" && shasum -a 256 Auvylet.zip > Auvylet.zip.sha256 && shasum -a 256 Auvylet.dmg > Auvylet.dmg.sha256 && shasum -a 256 FluxBar.zip > FluxBar.zip.sha256 && shasum -a 256 FluxBar.dmg > FluxBar.dmg.sha256 )

say "Done"
du -sh "$APP" "$DIST/Auvylet.zip" "$DIST/Auvylet.dmg" | sed 's/^/    /'
