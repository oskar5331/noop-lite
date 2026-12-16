# AGENTS.md — working on noop-lite

Instructions for any coding agent in this repo. `CLAUDE.md` only imports this file; edit here.

## What this is (hard scope limits)
A small, offline iPhone companion (iOS 17+) for a **WHOOP 5.0** strap, derived from
[ryanbr/noop](https://github.com/ryanbr/noop). Other straps, brands and platforms are out of scope.

MVP only: pair + auto-reconnect, background history sync, live HR, battery and wear state, silent
haptic alarm, local SQLite storage, CSV/JSON export, one simple daily view (resting HR, nightly
HRV RMSSD, sleep duration).

Out of scope, even if upstream has it: any server, account, telemetry, crash reporting or network
call; recovery/strain scoring models, AI coach, journals, imports, HealthKit, widgets, watch app,
Live Activities, i18n, design systems, parity harnesses, experimental probes. When in doubt, leave
it out. No WHOOP firmware, decompiled code, logos or assets; protocol facts live in the decoders and
`whoop_protocol.json`, never as hard-coded hex in app code.

## Commands
```sh
# Package tests (macOS, fastest loop; no strap or Xcode project needed)
cd Packages/WhoopProtocol && swift test
cd Packages/WhoopStore && swift test
swift test --filter Whoop5RRTests                    # one test class
swift test --filter Whoop5RRTests/testSomeCase       # one test

# Same on Linux (cloud containers): Docker image with system sqlite + snapshot-API stub.
# Start `dockerd` first if it isn't running; PROXY_CA only where outbound TLS goes through a proxy.
PROXY_CA=~/.ccr/ca-bundle.crt tools/linux-swift/test.sh Packages/WhoopStore

# Decode captured frames with the app's own decoder
cd Packages/WhoopProtocol && swift run whoop-decode --family whoop5 --hex <frame-hex>
```
Full Mac setup and build guide: [docs/BUILD_MAC.md](docs/BUILD_MAC.md). The iOS app (`App/`, planned) is built on a Mac:
`project.yml` is the source of truth; never commit the generated `.xcodeproj`.

## Architecture
Layering runs wire → storage → app; the deeper a change is (bytes or math), the further down it goes
and the more it must be covered by a `swift test` that needs no app, strap or CoreBluetooth.

- `Packages/WhoopProtocol` — pure and Linux-buildable. `Reassembler`/`Framing` split the BLE byte
  stream into CRC-checked frames (`FrameCheck`, `FrameRejectReason`); `Schema` loads packet layouts
  from `Resources/whoop_protocol.json` via `Bundle.module`; `Interpreter` turns frames into
  `ParsedFrame`; `Streams`/`HistoricalStreams` produce typed samples (`HRSample`, `RRInterval`,
  `BatterySample`, …). `DeviceFamily` and `Whoop5*` files hold WHOOP 5.0 ("puffin") specifics.
  Never import CoreBluetooth/UIKit here.
- `Packages/WhoopStore` — GRDB (pinned exact 6.29.3) over SQLite. `WhoopStore` is an `actor`;
  `Database.swift` holds the ordered migration list (append only, never edit a shipped migration);
  `StreamStore.insert(_:deviceId:)` writes decoded streams; `Cursors` track sync position;
  `Reads` serves queries (HR buckets, RR intervals). Some tables from upstream features remain in the
  migrations so existing schema history stays valid.
- `App/` (planned, see [docs/APP_TRIM.md](docs/APP_TRIM.md)) — CoreBluetooth manager, collector and
  history backfiller copied from upstream and trimmed, plus a new three-screen SwiftUI UI.

## Working rules
- Copy proven upstream code, then trim it; don't rewrite. Record every copy (path + upstream commit)
  in [UPSTREAM.md](UPSTREAM.md) so later upstream fixes can be applied by hand.
- Bluetooth connect / bond / reconnect / backfill logic encodes many field-found bugs. When trimming,
  remove whole features; never "simplify" retry, watchdog or bond handling.
- Package tests must pass before every commit.
- Subagents: Opus at most, never Fable. Use as few agents as the work allows.
- Everything here is under PolyForm Noncommercial 1.0.0 (inherited). Keep LICENSE, NOTICE and
  ATTRIBUTION.md intact.

## Reference
- Protocol docs: [docs/protocol/](docs/protocol/) (start with PROTOCOL.md, PROTOCOL_WHOOP5.md,
  PROTOCOL_ALARMS.md).
- Plan and MVP list: [docs/PLAN.md](docs/PLAN.md).
