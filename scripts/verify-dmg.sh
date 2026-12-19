#!/usr/bin/env bash
# Exercise Finder's install path: mount read-only, copy out, then launch the copied bundle.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DMG="${1:-$ROOT/dist/Auvylet.dmg}"
EXPECTED_APP="${2:-}"
WORK="$(mktemp -d)"
MOUNT="$WORK/mounted"
cleanup() {
  hdiutil detach "$MOUNT" -quiet 2>/dev/null || true
  rm -rf "$WORK"
}
trap cleanup EXIT
mkdir -p "$MOUNT" "$WORK/Applications With Spaces"
hdiutil verify "$DMG"
hdiutil attach -readonly -nobrowse -mountpoint "$MOUNT" "$DMG" >/dev/null
test "$(readlink "$MOUNT/Applications")" = /Applications
test -s "$MOUNT/Install Auvylet.txt"
MOUNTED_APP="$MOUNT/Auvylet.app"
[ -d "$MOUNTED_APP" ] || MOUNTED_APP="$MOUNT/FluxBar.app"
test -d "$MOUNTED_APP"
if [ -n "$EXPECTED_APP" ]; then
  # Reject a stale or mismatched installer even if its app has a valid signature.
  diff -qr "$EXPECTED_APP" "$MOUNTED_APP"
fi
APP="$WORK/Applications With Spaces/Auvylet.app"
ditto "$MOUNTED_APP" "$APP"
bash "$ROOT/scripts/verify-app.sh" "$APP"
