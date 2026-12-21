import XCTest
@testable import NoopLite

/// Pins the noop-lite fixes to the bond-loop pause from the 19-20 Dec 2026 field night (issue #31): the
/// parked reconnect must survive the trip running before teardown, and a 5.0 drop after an acked hello
/// must not count toward the WHOOP 4 bond-loop pause.
final class PausedReconnectPolicyTests: XCTestCase {
    private typealias P = PausedReconnectPolicy
    private let floor = BLEManager.bondLoopSalvageFloorSeconds

    /// The field bug: the trip fires while the link is still marked up. That must defer the park to
    /// link-down, never skip it.
    func testJustTrippedWhileLinkStillUp_defersToLinkDown() {
        XCTAssertEqual(P.parkStep(pausedForBondLoop: true, connected: true, intentionalDisconnect: false,
                                  secondsSincePauseTripped: nil, floorSeconds: floor), .parkWhenLinkDown)
    }

    func testJustTrippedWithLinkDown_parksNow() {
        XCTAssertEqual(P.parkStep(pausedForBondLoop: true, connected: false, intentionalDisconnect: false,
                                  secondsSincePauseTripped: nil, floorSeconds: floor), .park)
    }

    /// The floor still holds for re-parks (background refresh, paused disconnects): one per window.
    func testFloor_limitsReparks() {
        XCTAssertEqual(P.parkStep(pausedForBondLoop: true, connected: false, intentionalDisconnect: false,
                                  secondsSincePauseTripped: floor - 1, floorSeconds: floor), .skip)
        XCTAssertEqual(P.parkStep(pausedForBondLoop: true, connected: false, intentionalDisconnect: false,
                                  secondsSincePauseTripped: floor, floorSeconds: floor), .park)
    }

    func testNotPausedOrUserTeardown_skips() {
        XCTAssertEqual(P.parkStep(pausedForBondLoop: false, connected: false, intentionalDisconnect: false,
                                  secondsSincePauseTripped: nil, floorSeconds: floor), .skip)
        XCTAssertEqual(P.parkStep(pausedForBondLoop: true, connected: false, intentionalDisconnect: true,
                                  secondsSincePauseTripped: nil, floorSeconds: floor), .skip)
    }

    /// Agrees with upstream's gate wherever upstream would park, so the change only adds the deferral.
    func testMatchesUpstreamGateWhenLinkIsDown() {
        for since in [nil, 0, floor - 1, floor, floor * 3] as [TimeInterval?] {
            let upstream = BLEManager.shouldStandingConnectWhilePaused(
                pausedForBondLoop: true, connected: false, intentionalDisconnect: false,
                secondsSincePauseTripped: since)
            let ours = P.parkStep(pausedForBondLoop: true, connected: false, intentionalDisconnect: false,
                                  secondsSincePauseTripped: since, floorSeconds: floor)
            XCTAssertEqual(ours == .park, upstream, "since=\(String(describing: since))")
        }
    }

    func testBondLoopCountsOnWhoop4Only() {
        XCTAssertTrue(P.countsTowardBondLoop(isWhoop5: false))
        XCTAssertFalse(P.countsTowardBondLoop(isWhoop5: true))
    }

    /// The 20 Dec log shape on a 5.0: two drops ~1-2 s after an acked hello. With the gate the detector
    /// never sees a bond, so the streak never builds and the pause never trips.
    func testWhoop5PostHelloTimeouts_doNotTripTheDetector() {
        var detector = PostBondTimeoutLoopDetector()
        let counts = P.countsTowardBondLoop(isWhoop5: true)
        XCTAssertFalse(detector.connectionEnded(wasBonded: counts, secondsSinceBond: 2, timedOut: true))
        XCTAssertFalse(detector.connectionEnded(wasBonded: counts, secondsSinceBond: 1, timedOut: true))
        XCTAssertEqual(detector.consecutiveBondTimeouts, 0)
    }

    /// WHOOP 4 keeps upstream's behaviour: the same two drops trip it.
    func testWhoop4PostBondTimeouts_stillTrip() {
        var detector = PostBondTimeoutLoopDetector()
        let counts = P.countsTowardBondLoop(isWhoop5: false)
        XCTAssertFalse(detector.connectionEnded(wasBonded: counts, secondsSinceBond: 2, timedOut: true))
        XCTAssertTrue(detector.connectionEnded(wasBonded: counts, secondsSinceBond: 1, timedOut: true))
    }
}
