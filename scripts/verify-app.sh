#!/usr/bin/env bash
# Check the distributed bundle, without installing helpers or changing user settings.
set -euo pipefail

APP="${1:?Usage: verify-app.sh /path/to/Auvylet.app}"
codesign --verify --deep --strict "$APP"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")" = com.fluxbar.FluxBar
test "$(/usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$APP/Contents/Info.plist")" = true
test -s "$APP/Contents/Resources/AppIcon.icns"
test -d "$APP/Contents/Resources/GRDB_GRDB.bundle"
for binary in Auvylet auvylet-cli clip com.fluxbar.powerd auvylet-browser-host; do
  test -x "$APP/Contents/MacOS/$binary"
  # A developer-machine library path would make a copied DMG fail on another Mac.
  # Inspect both slices and keep only indented dependency records. Newer otool
  # prints a separate, unindented filename header for every architecture.
  DEPENDENCIES="$(otool -arch all -L "$APP/Contents/MacOS/$binary" | sed -n '/^[[:space:]]/p')"
  while read -r dependency _; do
    case "$dependency" in
      /System/*|/usr/lib/*|@rpath/*|@executable_path/*|@loader_path/*) ;;
      *) echo "Unexpected external dependency in $binary: $dependency" >&2; exit 1 ;;
    esac
  done <<< "$DEPENDENCIES"
done
"$APP/Contents/MacOS/Auvylet" --check-installation
"$APP/Contents/MacOS/auvylet-cli" --version
"$APP/Contents/MacOS/clip" --help >/dev/null
"$APP/Contents/MacOS/com.fluxbar.powerd" >/dev/null
