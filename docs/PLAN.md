# noop-lite: plan for a lightweight strap companion

Source reviewed: github.com/ryanbr/noop (main @ 2a1de76, Oct 2026)

## What the original is today
- About 650k lines across three apps that reimplement the same logic twice:
  Swift (macOS reference + iOS) and Kotlin (Android, ~315k lines on its own).
- Swift packages: StrandAnalytics 62k, WhoopProtocol 27k, WhoopStore 20k, StrandImport 16k,
  StrandDesign 13k, OuraProtocol 7k, PolarProtocol, NoopLocalAccess.
- Android: ui 91k, analytics 36k, ble 26k, data 11k, ingest 11k, protocol 10k, plus ai, push,
  testcentre, widget, oura, polar, alarm.
- Most of the weight is features beyond the strap: AI coach, lift log, journal, hydration, caffeine,
  breathing, Oura/Polar/Huami/Garmin/FTMS, Apple Health and WHOOP CSV import, widgets, watch app,
  i18n, a Swift-vs-Kotlin parity harness, and a large analytics engine.
- License: PolyForm Noncommercial 1.0.0. Copied code keeps that license and its notice
  ("Copyright 2026 NoopApp"); personal/non-commercial use is fine, commercial use is not.
  Protocol facts (UUIDs, frame layouts, CRC, offsets) are declared free to reuse.

## What is worth keeping (the working core)
- Packages/WhoopProtocol: pure frame parsing, CRC, decoders, with tests. Builds on Linux.
- A cut-down WhoopStore: SQLite schema for raw streams, cursors, paired device.
- The BLE connect / bond / reconnect / history-backfill logic for ONE platform. This is where the
  hard-won fixes live (bond watchdog, reconnect backoff, backfill drain), so copy, don't rewrite.
- Haptic alarm payloads (docs/PROTOCOL_ALARMS.md, HapticPayloads.swift).
- Protocol docs in docs/PROTOCOL_*.md as reference.

## MVP feature set
In: pair and auto-reconnect; background history sync; live heart rate; battery and wear state;
silent haptic alarm; local SQLite storage; CSV/JSON export of raw data; one simple daily view
(resting HR, nightly HRV (RMSSD), sleep duration from the strap's own data).
Out: AI coach, recovery/strain scoring models, lift log, journal, Oura/Polar/other brands, imports,
widgets, watch app, i18n, design system, parity harness, experimental probes.

## Repo options
A. Fork and prune. Keeps history and the GitHub fork link. But pruning ~90% of the code means
   every upstream merge conflicts, so the "pull upstream fixes" benefit mostly disappears.
B. New repo, copy the working core (recommended). Clean tree, only what works, LICENSE + NOTICE
   carried over, UPSTREAM.md records the source commit for each copied module so fixes can be
   cherry-picked by hand later.
C. New repo from scratch using only the protocol docs. Cleanest license (can choose your own),
   but re-learns every BLE pitfall the original already solved. Most work.

## Build plan (after the repo and platform are chosen)
0. Decide: repo option, phone platform (iPhone or Android), strap model (WHOOP 4.0 or 5.0/MG).
1. Remote node: private GitHub repo + a Claude Code cloud environment attached to it, with
   AGENTS.md stating scope rules (no server, no telemetry, MVP list above).
2. Parallel agents, one PR each:
   a. Protocol: import WhoopProtocol, drop probes/experiments, keep tests green on CI.
   b. Storage: minimal schema (hr, rr, battery, wear, sleep raw, sync cursor) + export.
   c. BLE service: connect/bond/reconnect/backfill for the chosen platform, copied and trimmed.
   d. UI shell: three screens (Now, History, Settings incl. alarm) on top of a and b.
3. CI: unit tests for protocol + storage on every PR; app build job for the chosen platform.
4. Field test on the real strap: overnight sync, reconnect after phone restart, alarm fires.
