#!/usr/bin/env bash
# Validate and package Firefox and Chromium browser extensions for website download and GitHub Releases.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

DIST="$ROOT/dist"
mkdir -p "$DIST"

for kind in firefox chromium; do
  DIR="$ROOT/Resources/BrowserMedia/$kind"
  test -f "$DIR/manifest.json"
  python3 -m json.tool "$DIR/manifest.json" >/dev/null
  test -f "$DIR/background.js"
  test -f "$DIR/content.js"
  if command -v node >/dev/null 2>&1; then
    node --check "$DIR/background.js"
    node --check "$DIR/content.js"
  fi
done

rm -f "$DIST/auvylet-firefox-extension.zip" "$DIST/auvylet-firefox-extension.xpi" "$DIST/auvylet-chromium-extension.zip"
rm -f "$DIST/auvylet-firefox-extension.zip.sha256" "$DIST/auvylet-firefox-extension.xpi.sha256" "$DIST/auvylet-chromium-extension.zip.sha256"

(
  cd "$ROOT/Resources/BrowserMedia/firefox"
  zip -q -r "$DIST/auvylet-firefox-extension.zip" manifest.json background.js content.js icon.svg
)
cp "$DIST/auvylet-firefox-extension.zip" "$DIST/auvylet-firefox-extension.xpi"

(
  cd "$ROOT/Resources/BrowserMedia/chromium"
  zip -q -r "$DIST/auvylet-chromium-extension.zip" manifest.json background.js content.js icon-48.png icon-128.png
)

for artifact in auvylet-firefox-extension.zip auvylet-firefox-extension.xpi auvylet-chromium-extension.zip; do
  (cd "$DIST" && shasum -a 256 "$artifact" > "$artifact.sha256")
  echo "Packaged dist/$artifact"
done
