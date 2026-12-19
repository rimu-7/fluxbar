#!/usr/bin/env bash
# Fail before expensive builds if the version, tag or release notes disagree.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' "$ROOT/Sources/ClipCore/FluxBarInfo.swift")"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z]+([.-][0-9A-Za-z]+)*)?$ ]] || {
  echo "Invalid release version: $VERSION" >&2; exit 1;
}
if [ -n "${1:-}" ] && [ "$1" != "v$VERSION" ]; then
  echo "Tag $1 does not match Auvylet version $VERSION" >&2; exit 1
fi
NOTES="$ROOT/docs/releases/v$VERSION.md"
test -s "$NOTES" || { echo "Missing release notes: $NOTES" >&2; exit 1; }
grep -Eq "^# (Auvylet|FluxBar) $VERSION$" "$NOTES" || { echo "Release notes heading does not match $VERSION" >&2; exit 1; }
printf 'Release metadata verified: Auvylet %s\n' "$VERSION"
