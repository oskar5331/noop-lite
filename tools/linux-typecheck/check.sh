#!/bin/bash
# Type-check App/Sources (minus SwiftUI files) and AppTests on Linux in Docker against stub
# CoreBluetooth/Combine. Build only: Linux XCTest can't run @MainActor tests; CI runs them on iOS.
set -e
here="$(cd "$(dirname "$0")" && pwd)"; repo="$(cd "$here/../.." && pwd)"
src="$here/Sources/AppCore"; rm -rf "$src"; mkdir -p "$src"
# Mirror non-UI app sources (copies, not symlinks, so Docker sees them under /w).
for d in BLE Collect Data App Debug UI/Theme Workout; do
  [ -d "$repo/App/Sources/$d" ] || continue
  for f in "$repo/App/Sources/$d"/*.swift; do
    grep -qE '^import SwiftUI' "$f" && continue
    sed -E "s/^import Combine$/import CombineStub/" "$f" > "$src/$(basename "$f")"
  done
done
# Mirror app tests (non-SwiftUI) as AppCoreTests; resources go to Tests/AppCoreTests/Resources.
tst="$here/Tests/AppCoreTests"; rm -rf "$tst"; mkdir -p "$tst/Resources"
for f in $(find "$repo/AppTests" -name "*.swift"); do
  [ -e "$f" ] || continue
  grep -qE '^import SwiftUI' "$f" && continue
  sed -E -e "s/^@testable import NoopLite$/@testable import AppCore/" -e "s/^import Combine$/import CombineStub/" "$f" > "$tst/$(basename "$f")"
done
[ -d "$repo/AppTests/Resources" ] && cp -R "$repo/AppTests/Resources/." "$tst/Resources/"
docker build -q -t noop-lite-swift "$repo/tools/linux-swift" >/dev/null
extra=(); [ -n "$PROXY_CA" ] && extra=(-e GIT_SSL_CAINFO=/ca.crt -e SSL_CERT_FILE=/ca.crt -v "$PROXY_CA":/ca.crt:ro)
docker run --rm --network host -e HTTPS_PROXY -e HTTP_PROXY "${extra[@]}" -v swiftcache:/root/.cache \
  -v "$repo":/w -w /w/tools/linux-typecheck noop-lite-swift swift build --build-tests -Xlinker -lsqlsnapstub "$@" 2>&1 | grep -E "error:|Executed|failed \(|: error" | sed -e "s|/w/tools/linux-typecheck/Sources/AppCore/||" -e "s|/w/tools/linux-typecheck/Tests/AppCoreTests/||" | sort -u; true
