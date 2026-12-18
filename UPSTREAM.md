# Upstream provenance

Code here was copied from https://github.com/ryanbr/noop and then trimmed.
To pull a later upstream fix, diff the upstream path from the commit below and apply by hand.

| Local path | Upstream path | Upstream commit |
|---|---|---|
| Packages/WhoopProtocol | Packages/WhoopProtocol (minus experiment CLIs, config-write gate, probes, optical/FTMS/Oura extras) | 2a1de76 |
| docs/protocol | docs/PROTOCOL*.md, docs/WHOOP5_DEEP_DATA.md | 2a1de76 |
| Packages/WhoopStore | Packages/WhoopStore (minus Oura, lift log, lab markers, coach, journal, backup, Apple steps) | 2a1de76 |
| App/Sources/BLE/BLEManager.swift | Strand/BLE/BLEManager.swift (minus probes, ECG, R22 deep data, reboot/rename, broadcast HR, raw/ground-truth capture, Test Centre lines, puffin recorders, reject archive, inactivity reminder; send allowlist narrowed to match; plus the StrapTransport seam and `attachStore` split of `bootstrapStore`) | 2a1de76 |
| App/Sources/BLE/FrameRouter.swift, LiveState.swift | Strand/BLE/ (minus Test Centre, probe/Oura/sensor/battery-estimate fields, on-disk StrapLogArchive, LiveConsoleReadout) | 2a1de76 |
| App/Sources/BLE/{BackfillPolicy, ClientHelloOutcome, Commands, DisUnbondedRead, FirmwareAttribution, GattCapability, HelloSuppression, LastSyncAttribution, LiveHeartRateReadability, PendingConnectReplay, PendingSyncDiagnostic, PuffinEventLog, StandardHeartRate, StuckStrapDetector, Whoop4BondAck, WhoopModel}.swift | Strand/BLE/ (same names; PuffinEventLog reads its toggle key directly) | 2a1de76 |
| App/Sources/BLE/AlarmReadback.swift | Packages/StrandAnalytics/Sources/StrandAnalytics/AlarmReadback.swift | 2a1de76 |
| App/Sources/Collect/Collector.swift, Backfiller.swift | Strand/Collect/ (minus raw outbox / raw-capture window, R-R census, LivePersistTrace, SpO2 RE dump, Test Centre connection lines) | 2a1de76 |
| App/Sources/Collect/{ClockCorrelation, ClockPolicy, PrunePolicy, StorePaths}.swift | Strand/Collect/ | 2a1de76 |
| App/Sources/Data/DeviceRegistry.swift | Strand/Data/DeviceRegistry.swift (minus IMU session file cleanup) | 2a1de76 |
| App/Sources/App/AppModel.swift | Strand/App/AppModel.swift: only `logTimeFormatter`/`stamped`, `scan`, `applySmartAlarm`, `nextSmartAlarmDate`, the alarm re-apply wiring and daily re-arm; the rest is new | 2a1de76 |
| AppTests/*Tests.swift (except FakeStrapTests, NightMetricsTests, RepositoryTests, ContinuousSyncTests, StreamDiagnosticsTests, SmokeTests) | StrandTests/ (import renamed; test fakes lost the removed `enqueueRawBatch` requirement) | 2a1de76 |
| AppTests/Resources/whoop5_rr_paired_capture.json | StrandTests/Resources/ | 2a1de76 |
| Packages/WhoopProtocol/Sources/WhoopProtocol/{DeviceConfigWriteGate, DeviceConfigReadProbe}.swift (+ their tests) | Packages/WhoopProtocol/ (same names; `FeatureFlagProbe` reduced to `resultLabel`, two test opcodes inlined) | 2a1de76 |
| BLEManager `setBroadcastHr` + its write-ack / read-back handlers, `startLiveMotion`/`stopLiveMotion`, motion fail-safe | Strand/BLE/BLEManager.swift `setBroadcastHr`, `startGroundTruthRawCapture`/`stopGroundTruthRawCapture`, `stopUnexpectedRealtimeImu` (5.0 only, no ECG gate) | 2a1de76 |
| App/Sources/Workout/WorkoutCatalog.swift | Strand/Data/WorkoutCatalog.swift (as is) | 2a1de76 |
| App/Sources/Workout/WorkoutRecents.swift | Strand/Data/RecentSportsPrefs.swift (logic; renamed, key `noopLite.workout.recents`, cap 5, `UserDefaults` passed in) | 2a1de76 |
| App/Sources/Workout/ActiveWorkoutState.swift | Strand/App/ActiveWorkoutPersistence.swift (encode/decode/store/load/clear approach only; no HR samples) | 2a1de76 |
| App/Sources/Workout/WorkoutLiveActivity.swift | Strand/Widgets/LiveActivityController.swift (start / update / stale date / 8 h renewal / end, trimmed; pacing moved to `LiveActivityUpdatePolicy`) | 2a1de76 |
| App/Shared/WorkoutActivityAttributes.swift | StrandiOSShared/LiveActivityAttributes.swift (attributes shape only) | 2a1de76 |
| App/Widgets/{NoopLiteWidgetBundle, WorkoutLiveActivity}.swift, App/Widgets/Info.plist | StrandiOSWidgets/{NOOPWidgetBundle, NOOPLiveActivity}.swift, Info.plist (layout rewritten for the workout banner; no app group) | 2a1de76 |
| App/Sources/App/TestCardController.swift | StrandiOS/Widgets/SyncLiveActivityController.swift `startFromShortcut` / `request` and StrandiOS/App/AppModel+iOS.swift `startStrapSyncFromShortcut` wait-for-model loop (trimmed to one start / end, plus Probe lines) | 2a1de76 |
| App/Sources/App/TestCardIntent.swift | StrandiOS/System/NOOPAppIntents.swift `SyncStrapIntent` + `NOOPShortcuts` (one intent; queue removed) | 2a1de76 |
| App/Shared/TestCardActivityAttributes.swift, App/Widgets/TestCardLiveActivity.swift | StrandiOSShared/SyncActivityAttributes.swift, StrandiOSWidgets/SyncLiveActivity.swift (shape only; layout rewritten for the test card) | 2a1de76 |
| AppModel `static weak var shared` | Strand/App/AppModel.swift `shared` (#42) | 2a1de76 |
| App/Sources/App/BatteryAlertPolicy.swift, AppTests/BatteryAlertPolicyTests.swift | Strand/System/BatteryNotifier.swift (`BatteryAlertPolicy` only, made top-level), StrandTests/BatteryAlertPolicyTests.swift (minus the BatteryEstimator critical-alert tests) | 2a1de76 |

New in noop-lite (no upstream counterpart): `App/Sources/Workout/{RestCueSchedule, WorkoutTickThrottle, WorkoutGraphRange, PostSyncRecount, LiveActivityIntent}.swift`, `App/Sources/Data/WorkoutDynamicAxis.swift`, `AppTests/{RestCueScheduleTests, WorkoutTickThrottleTests, WorkoutDynamicAxisTests, LiveActivityIntentTests}.swift`, `App/Sources/Workout/LiveActivityUpdatePolicy.swift`, `AppTests/LiveActivityUpdatePolicyTests.swift`, `App/Sources/BLE/{StrapTransport, StreamDiagnostics, StandardHRPause, RadioOffLink}.swift`, `App/Sources/App/{StrapOffReminderPlan, StrapOffReminder, BatteryAlerts}.swift`,
`App/Sources/Data/{NightMetrics, Repository, LiveMetrics, HRCoverage, StepTotals, SqueezeAxis, LivePlot}.swift` (Repository replaces upstream's 3.5k-line one),
`App/Sources/UI/*` (incl. `UI/Theme`, `UI/Components`), `App/Resources/Theme/tokens.json` (from the noop-lite CVI design system), `tools/gen-theme/`, `App/Sources/App/{NoopLiteApp, GlanceLogic}.swift`, the app icon, `AppTests/Support/FakeStrap.swift`,
`AppTests/{FakeStrapTests, NightMetricsTests, RepositoryTests, ContinuousSyncTests, StreamDiagnosticsTests, GlanceLogicTests, SqueezeAxisTests, ThemeTokensTests}.swift`, `App/Sources/App/StrapProbe.swift`, `App/Sources/Debug/*`, `App/Sources/Workout/{WorkoutSetup, RestTimer, WorkoutFacts, DoubleTapDelay, WorkoutRecorder, DoubleTapTest, WorkoutText, WorkoutTypeSections}.swift`, `App/Sources/App/DoubleTapNotifier.swift`, `App/Sources/UI/DoubleTapTestSection.swift`, the workout screens (`App/Sources/UI/{WorkoutsView, WorkoutSetupView, WorkoutTypePicker, WorkoutRecordingView, WorkoutLauncher, HoldToConfirmButton, StrapStatusItems, HRGraphCard}.swift`, `App/Sources/App/AppModel+WorkoutUI.swift`, `App/Sources/App/WorkoutDetail.swift`, `App/Sources/UI/WorkoutSummaryView.swift`, `AppTests/WorkoutDetailTests.swift`; `HRGraphCard` is `LiveHRChart` moved out of `LiveView.swift`), `tools/linux-typecheck/Sources/UserNotifications` (stub) (and the noop-lite parts of `WorkoutRecents`, `ActiveWorkoutState`), `Packages/WhoopStore/Sources/WhoopStore/WorkoutStore.swift` (+ migration `v49-workouts`), `AppTests/{WorkoutRealtimeTests, WorkoutRecorderTests, DoubleTapTestTests, WorkoutSetupTests, RestTimerTests, ActiveWorkoutStateTests, WorkoutFactsTests, DoubleTapDelayTests, WorkoutRecentsTests, WorkoutTextTests}.swift`, `Packages/DebugLog`, `.swiftlint.yml`, `AppTests/Resources/whoop5_offload.json` (real
WHOOP 5.0 frames from `Packages/WhoopProtocol/Tests/.../Whoop5HistoricalTests.swift`; the second
HISTORY_END and the HISTORY_COMPLETE are those frames with the trim / meta-type byte changed and CRCs
recomputed), `tools/linux-typecheck/`. `LiveState.hrSession` / `noteSessionGap` (Live graph session buffer) are
noop-lite additions inside the upstream `LiveState.swift`; so is `onDoubleTap` taking the strap event timestamp (`(Int?) -> Void`, passed by `FrameRouter.dispatchDoubleTapOnce`). `BLEManager` gained `workoutWantsRealtime` / `setWorkoutWantsRealtime(_:)` as a third input to the realtime-HR want (reconcile, keep-alive and both post-bond arm sites), `realtimeArmed = false` in `detachTransportForTesting`, and `rearmRealtimeAfterBondForTesting`.
