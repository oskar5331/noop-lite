# noop-lite — rules for agents

## Scope (hard limits)
- iPhone app (iOS 17+) for a WHOOP 5.0 strap. Other straps, platforms and brands are out of scope.
- MVP only: pair + auto-reconnect, background history sync, live HR, battery and wear state,
  silent haptic alarm, local SQLite storage, CSV/JSON export, one simple daily view
  (resting HR, nightly HRV RMSSD, sleep duration).
- No server, account, telemetry, crash reporting, or network calls of any kind.
- Do not add: scoring models (recovery/strain), AI coach, journals, imports, widgets, watch app,
  i18n, design systems, parity harnesses, experimental probes. When in doubt, leave it out.
- No WHOOP firmware, decompiled code, logos or assets. Protocol facts live in the decoders,
  never as hard-coded hex in app code.

## Layout
- `Packages/WhoopProtocol` — pure frame parse/CRC/decode. No CoreBluetooth/UIKit imports. Builds on Linux.
- `Packages/WhoopStore` — GRDB/SQLite storage: migrations, streams, cursors, reads.
- `App/` — iOS app: BLE, sync, UI (planned). `project.yml` is the XcodeGen source; never commit the .xcodeproj.

## Working rules
- Copy proven upstream code rather than rewriting it, then trim. Record every copy in UPSTREAM.md.
- Bluetooth connect/bond/reconnect logic is hard-won; when trimming it, remove whole features,
  don't "simplify" retry or bond handling.
- Package tests: `cd Packages/<Name> && swift test`. They must pass before committing.
- Subagents: Opus at most, never Fable. Keep agent count and token use low.
- License: PolyForm Noncommercial 1.0.0 applies to everything here. Keep LICENSE and NOTICE.

## Running package tests on Linux
`PROXY_CA=~/.ccr/ca-bundle.crt tools/linux-swift/test.sh Packages/WhoopStore` (start `dockerd` first in a
cloud container). The image stubs sqlite3_snapshot_* because Ubuntu's sqlite lacks it; on macOS use plain `swift test`.
