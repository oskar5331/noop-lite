#!/bin/bash
# Type-check App/Sources (minus SwiftUI/UIKit files) on Linux in Docker. See Package.swift.
set -e
here="$(cd "$(dirname "$0")" && pwd)"; repo="$(cd "$here/../.." && pwd)"
src="$here/Sources/AppCore"; rm -rf "$src"; mkdir -p "$src"
# Mirror non-UI app sources (copies, not symlinks, so Docker sees them under /w).
for d in BLE Collect Data App; do
  [ -d "$repo/App/Sources/$d" ] || continue
  for f in "$repo/App/Sources/$d"/*.swift; do
    grep -qE '^import SwiftUI' "$f" && continue
    sed -E "s/^import Combine$/import CombineStub/" "$f" > "$src/$(basename "$f")"
  done
done
docker build -q -t noop-lite-swift "$repo/tools/linux-swift" >/dev/null
extra=(); [ -n "$PROXY_CA" ] && extra=(-e GIT_SSL_CAINFO=/ca.crt -e SSL_CERT_FILE=/ca.crt -v "$PROXY_CA":/ca.crt:ro)
docker run --rm --network host -e HTTPS_PROXY -e HTTP_PROXY "${extra[@]}" -v swiftcache:/root/.cache \
  -v "$repo":/w -w /w/tools/linux-typecheck noop-lite-swift swift build "$@" 2>&1 | grep -E "error:" | sed "s|/w/tools/linux-typecheck/Sources/AppCore/||" | sort -u; true
