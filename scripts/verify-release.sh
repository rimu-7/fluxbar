#!/usr/bin/env bash
# Check both distribution formats using the same checks locally and in Actions.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST="${1:-$ROOT/dist}"
DIST="$(cd "$DIST" && pwd)"
APP="$DIST/FluxBar.app"
VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' "$ROOT/Sources/ClipCore/FluxBarInfo.swift")"
bash "$ROOT/scripts/check-release.sh"
bash "$ROOT/scripts/verify-app.sh" "$APP"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")" = "$VERSION"
test "$("$APP/Contents/MacOS/flux" --version)" = "$VERSION"
if [ "${UNIVERSAL:-0}" = 1 ]; then
  for binary in FluxBar flux clip com.fluxbar.powerd; do
    ARCHS="$(lipo -archs "$APP/Contents/MacOS/$binary")"
    [[ "$ARCHS" == *arm64* && "$ARCHS" == *x86_64* ]] || {
      echo "$binary is not universal ($ARCHS)" >&2; exit 1;
    }
  done
fi
(
  cd "$DIST"
  shasum -a 256 -c FluxBar.zip.sha256
  shasum -a 256 -c FluxBar.dmg.sha256
)
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
ditto -x -k "$DIST/FluxBar.zip" "$WORK"
diff -qr "$APP" "$WORK/FluxBar.app"
bash "$ROOT/scripts/verify-app.sh" "$WORK/FluxBar.app"
bash "$ROOT/scripts/verify-dmg.sh" "$DIST/FluxBar.dmg" "$APP"
printf 'Verified FluxBar %s: app, ZIP, checksums and DMG installation.\n' "$VERSION"
