import XCTest
@testable import NoopLite

/// Background sync: the BGAppRefreshTask policy and the wake / offload bookkeeping behind its log lines.
final class BackgroundSyncTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Scheduler policy

    func testEarliestBeginIsFifteenMinutesOut() {
        XCTAssertEqual(BackgroundSyncScheduler.earliestBeginDate(now: t0).timeIntervalSince(t0), 900)
    }

    func testTaskIdentifierFollowsBundleId() {
        XCTAssertEqual(BackgroundSyncScheduler.taskIdentifier(bundleId: "org.me.nooplite"), "org.me.nooplite.bgsync")
        XCTAssertEqual(BackgroundSyncScheduler.taskIdentifier(bundleId: nil), "com.example.nooplite.bgsync")
    }

    func testPlan() {
        typealias S = BackgroundSyncScheduler
        XCTAssertEqual(S.plan(connected: true, bonded: true, backfilling: false), .startOffload)
        XCTAssertEqual(S.plan(connected: true, bonded: true, backfilling: true), .joinOffload)
        XCTAssertEqual(S.plan(connected: true, bonded: false, backfilling: false), .awaitReconnect)
        XCTAssertEqual(S.plan(connected: false, bonded: true, backfilling: false), .awaitReconnect)
    }

    /// Field log 20 Dec 2026: a paused link sat 9.5 h with refreshes doing nothing. While paused and
    /// unlinked, a refresh re-parks the standing connect; a live link keeps its normal plan.
    func testPlan_pausedWithoutLinkRetriesTheParkedConnect() {
        typealias S = BackgroundSyncScheduler
        XCTAssertEqual(S.plan(connected: false, bonded: false, backfilling: false, reconnectPaused: true),
                       .retryPausedReconnect)
        XCTAssertEqual(S.plan(connected: false, bonded: false, backfilling: false, reconnectPaused: false),
                       .awaitReconnect)
        XCTAssertEqual(S.plan(connected: true, bonded: false, backfilling: false, reconnectPaused: true),
                       .awaitReconnect)
        XCTAssertEqual(S.plan(connected: true, bonded: true, backfilling: false, reconnectPaused: true),
                       .startOffload)
    }

    func testBackgroundTaskOnlyForBackgroundOffloadNotYetHeld() {
        typealias S = BackgroundSyncScheduler
        XCTAssertTrue(S.needsBackgroundTask(inBackground: true, offloadRunning: true, alreadyHeld: false))
        XCTAssertFalse(S.needsBackgroundTask(inBackground: false, offloadRunning: true, alreadyHeld: false))
        XCTAssertFalse(S.needsBackgroundTask(inBackground: true, offloadRunning: false, alreadyHeld: false))
        XCTAssertFalse(S.needsBackgroundTask(inBackground: true, offloadRunning: true, alreadyHeld: true))
    }

    // MARK: Wake lines

    func testAlwaysLoggedSources() {
        var log = SyncWakeLog()
        let line = log.wake(.bgRefresh, now: t0, inBackground: true, liveHrInBackground: true,
                            lastSyncAt: t0.addingTimeInterval(-903))
        XCTAssertEqual(line, "Wake: source=bgRefresh bg=yes sinceSync=903s")
        XCTAssertEqual(log.wake(.foreground, now: t0, inBackground: false, liveHrInBackground: true, lastSyncAt: nil),
                       "Wake: source=foreground bg=no sinceSync=--")
        XCTAssertNotNil(log.wake(.connect, now: t0, inBackground: false, liveHrInBackground: true, lastSyncAt: nil))
    }

    func testHrPacketsLogOnlyWhenTheyResumeASuspendedApp() {
        var log = SyncWakeLog()
        XCTAssertNil(log.wake(.hrPacket, now: t0, inBackground: false, liveHrInBackground: true, lastSyncAt: nil))
        XCTAssertNil(log.wake(.hrPacket, now: t0.addingTimeInterval(1), inBackground: true,
                              liveHrInBackground: true, lastSyncAt: nil))
        let resumed = log.wake(.hrPacket, now: t0.addingTimeInterval(61), inBackground: true,
                               liveHrInBackground: true, lastSyncAt: nil)
        XCTAssertEqual(resumed, "Wake: source=hrPacket bg=yes sinceSync=--")
        XCTAssertNil(log.wake(.hrPacket, now: t0.addingTimeInterval(62), inBackground: true,
                              liveHrInBackground: true, lastSyncAt: nil))
    }

    func testStrapEventGapsLoggedWhileLiveHrIsOff() {
        var log = SyncWakeLog()
        let first = log.wake(.strapEvent, now: t0, inBackground: true, liveHrInBackground: false, lastSyncAt: nil)
        XCTAssertEqual(first, "Wake: source=strapEvent bg=yes sinceSync=-- eventGap=--")
        let second = log.wake(.strapEvent, now: t0.addingTimeInterval(91), inBackground: true,
                              liveHrInBackground: false, lastSyncAt: t0)
        XCTAssertEqual(second, "Wake: source=strapEvent bg=yes sinceSync=91s eventGap=91s")
    }

    func testStrapEventsWithLiveHrOnLogOnlyOnResume() {
        var log = SyncWakeLog()
        _ = log.wake(.hrPacket, now: t0, inBackground: true, liveHrInBackground: true, lastSyncAt: nil)
        XCTAssertNil(log.wake(.strapEvent, now: t0.addingTimeInterval(1), inBackground: true,
                              liveHrInBackground: true, lastSyncAt: nil))
        XCTAssertNil(log.wake(.strapEvent, now: t0.addingTimeInterval(100), inBackground: false,
                              liveHrInBackground: true, lastSyncAt: nil))
        XCTAssertEqual(log.lastStrapEventAt, t0.addingTimeInterval(100))
    }

    // MARK: Offload bookkeeping

    func testOffloadDurationRowsAndBattery() {
        var log = SyncWakeLog()
        let start = log.offloadStarted(now: t0, inBackground: true, batteryPct: 78.4,
                                       lastSyncAt: t0.addingTimeInterval(-1_200))
        XCTAssertEqual(start, "Sync: offload started bg=yes sinceSync=1200s battery=78%")
        XCTAssertEqual(log.offloadStartedAt, t0)
        let end = log.offloadEnded(now: t0.addingTimeInterval(42.4), rows: 1_234, batteryPct: 78)
        XCTAssertEqual(end, "Sync: offload ended after 42s rows=1234 battery=78%")
        XCTAssertNil(log.offloadStartedAt)
        XCTAssertEqual(log.offloadEnded(now: t0, rows: 0, batteryPct: nil),
                       "Sync: offload ended after -- rows=0 battery=--")
    }

    func testSecondsFormatting() {
        XCTAssertEqual(SyncWakeLog.seconds(nil), "--")
        XCTAssertEqual(SyncWakeLog.seconds(.infinity), "--")
        XCTAssertEqual(SyncWakeLog.seconds(29.6), "30s")
        XCTAssertEqual(SyncWakeLog.seconds(Double.greatestFiniteMagnitude), "unbounded")
    }
}
