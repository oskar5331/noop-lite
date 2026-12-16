#!/bin/bash
# Run a package's tests on Linux in Docker (no Mac needed). On macOS just run `swift test` in the package.
# usage: tools/linux-swift/test.sh Packages/WhoopStore
set -e
here="$(cd "$(dirname "$0")" && pwd)"; repo="$(cd "$here/../.." && pwd)"
docker build -q -t noop-lite-swift "$here" >/dev/null
extra=(); [ -n "$PROXY_CA" ] && extra=(-e GIT_SSL_CAINFO=/ca.crt -e SSL_CERT_FILE=/ca.crt -v "$PROXY_CA":/ca.crt:ro)
docker run --rm --network host -e HTTPS_PROXY -e HTTP_PROXY "${extra[@]}" -v swiftcache:/root/.cache \
  -v "$repo":/w -w "/w/$1" noop-lite-swift swift test -Xlinker -lsqlsnapstub
