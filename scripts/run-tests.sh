#!/bin/bash
# Swift Testing discovers every @Test and returns a failure status for any failed assertion.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
export SWIFT_EXEC_MANIFEST="${SWIFT_EXEC_MANIFEST:-$ROOT/scripts/swiftc-manifest}"
export SDKROOT="${SDKROOT:-$(bash "$ROOT/scripts/select-sdk.sh")}"
# Some CLT distributions ship TestingMacros but omit it from the driver’s plugin map.
PLUGIN="$(dirname "$(xcrun --find swiftc)")/../lib/swift/host/plugins/testing/libTestingMacros.dylib"
if [ -f "$PLUGIN" ]; then
  exec swift test -Xswiftc -load-plugin-library -Xswiftc "$PLUGIN" "$@"
fi
exec swift test "$@"
