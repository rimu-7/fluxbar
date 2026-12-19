#!/usr/bin/env bash
# Publish only after every installer/update asset has reached a draft release.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TAG="${1:?Usage: publish-release.sh vX.Y.Z}"
bash "$ROOT/scripts/check-release.sh" "$TAG"
NOTES="$ROOT/docs/releases/$TAG.md"
FILES=("$ROOT/dist/Auvylet.zip" "$ROOT/dist/Auvylet.zip.sha256" "$ROOT/dist/Auvylet.dmg" "$ROOT/dist/Auvylet.dmg.sha256" "$ROOT/dist/FluxBar.zip" "$ROOT/dist/FluxBar.zip.sha256" "$ROOT/dist/FluxBar.dmg" "$ROOT/dist/FluxBar.dmg.sha256")
for file in "${FILES[@]}"; do test -s "$file" || { echo "Missing release asset: $file" >&2; exit 1; }; done
if DRAFT="$(gh release view "$TAG" --json isDraft --jq .isDraft 2>/dev/null)"; then
  if [ "$DRAFT" = false ]; then
    echo "$TAG is already published; preserving its assets and release notes."
    exit 0
  fi
  gh release edit "$TAG" --notes-file "$NOTES"
else
  OPTIONS=(--draft --verify-tag --title "Auvylet ${TAG#v}" --notes-file "$NOTES")
  if [[ "$TAG" == *-* ]]; then OPTIONS+=(--prerelease); fi
  gh release create "$TAG" "${OPTIONS[@]}"
fi
gh release upload "$TAG" "${FILES[@]}" --clobber
ASSETS="$(gh release view "$TAG" --json assets --jq '.assets[].name')"
for file in "${FILES[@]}"; do
  grep -Fxq "$(basename "$file")" <<< "$ASSETS" || { echo "Uploaded release asset missing: $file" >&2; exit 1; }
done
OPTIONS=(--draft=false)
if [[ "$TAG" == *-* ]]; then OPTIONS+=(--latest=false); else OPTIONS+=(--latest); fi
gh release edit "$TAG" "${OPTIONS[@]}"
