# App layer: what to copy from upstream and how to trim it

Do this on a Mac with Xcode so every step compiles. Upstream checkout: ryanbr/noop at the commit in
UPSTREAM.md. Target: `App/` (iOS 17, one XcodeGen target `NoopLite`), depending on the local
`Packages/WhoopProtocol` and `Packages/WhoopStore`.

## Method
1. Copy the "keep" files below into `App/`, write `project.yml`, run `xcodegen generate`.
2. Build. For each error, delete the feature that causes it (Oura, other brands, experiments,
   coach, lift, HealthKit, widgets, Live Activities, analytics engine); don't stub it with fakes.
3. Never "simplify" bond / reconnect / backfill retry logic. Remove whole features only.
4. Commit after each green build. Record copied paths in UPSTREAM.md.

## Keep (copy, then trim)
- BLE: BLEManager (7.7k lines: the main trim job), FrameRouter, LiveState, Commands, BackfillPolicy,
  GattCapability, ClientHelloOutcome, HelloSuppression, LastSyncAttribution, PendingConnectReplay,
  PendingSyncDiagnostic, StuckStrapDetector, WhoopModel, LiveHRSource, LiveHeartRateReadability,
  DisUnbondedRead, FirmwareAttribution, Whoop4BondAck (only if BLEManager needs it), PuffinEventLog
  (Puffin = WHOOP 5.0 codename; this one is core).
- Collect: Collector, Backfiller, ClockPolicy, ClockCorrelation, PrunePolicy, StorePaths.
- Data: Repository (heavy trim: keep sync, reads, export; drop IntelligenceEngine and scoring),
  CsvExport, HapticPrefs, DeviceRegistry, Units.
- App: AppModel (heavy trim) + StrandiOS/App/StrandiOSApp.swift as the starting @main.
- Screens (as references for the new UI): DevicesView (pairing), LiveView (live HR), SmartAlarmView
  (haptic alarm; keep only a fixed-time silent alarm).
- iOS: StrandiOS/System/SyncKeepAwake.swift, Info.plist keys: bluetooth-central background mode,
  NSBluetoothAlwaysUsageDescription.

## Drop
Oura*, Huami*, FTMS*, Garmin*, HrBroadcaster, StandardHRSource, ExperimentalBrand, SourceCoordinator
(unless BLEManager can't run without it), PuffinExperiment, PuffinDeepBufferLog, PuffinFrameRecorder,
StrapLogArchive, RawHistoryArchive, RawDataSessionStore, ImuSessionFileStore, RawCaptureWindow,
everything in AI/, Liquid/, MenuBar/, Onboarding/ (replace with one permission screen), Health/,
widgets, watch, Live Activities, App Intents, i18n, StrandDesign, StrandAnalytics, StrandImport.

## New UI (SwiftUI, plain system styling)
- Now: connection state, live HR, battery, worn/not worn, last sync time, "Sync now".
- History: per-night list with sleep duration, resting HR, HRV (RMSSD). Compute these directly from
  stored HR/RR and the strap's sleep-state samples; small pure functions with unit tests.
- Settings: pair/unpair, silent alarm time + on/off, export CSV/JSON via the share sheet.

## Signing contract (must match docs/BUILD_MAC.md)
`project.yml` reads `Config/Local.xcconfig` (gitignored, optional) for `BUNDLE_ID_PREFIX` and
`DEVELOPMENT_TEAM`. Bundle id: `$(BUNDLE_ID_PREFIX).nooplite`, default prefix `com.example`.
Project/scheme name: `NoopLite`.
