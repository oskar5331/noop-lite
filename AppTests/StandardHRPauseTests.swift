import XCTest
@testable import NoopLite

/// Live heart rate Auto (formerly "Live HR in background" off) must really stop the per-second standard heart rate in the background.
@MainActor
final class StandardHRPauseTests: XCTestCase {

    func testPausesOnlyInBackgroundWithLiveHrOffAndNoWorkout() {
        XCTAssertTrue(StandardHRPause.shouldPause(appActive: false, liveHrInBackground: false, workoutRecording: false))
    }

    func testKeepsStandardHrWhileTheAppIsOpen() {
        XCTAssertFalse(StandardHRPause.shouldPause(appActive: true, liveHrInBackground: false, workoutRecording: false))
    }

    func testKeepsStandardHrWhenLiveHrInBackgroundIsOn() {
        XCTAssertFalse(StandardHRPause.shouldPause(appActive: false, liveHrInBackground: true, workoutRecording: false))
    }

    func testKeepsStandardHrWhileAWorkoutRecords() {
        XCTAssertFalse(StandardHRPause.shouldPause(appActive: false, liveHrInBackground: false, workoutRecording: true))
    }

    func testLinkGoesQuietOnlyOnceBonded() {
        XCTAssertTrue(StandardHRPause.linkShouldBeQuiet(paused: true, bonded: true))
        XCTAssertFalse(StandardHRPause.linkShouldBeQuiet(paused: true, bonded: false))
        XCTAssertFalse(StandardHRPause.linkShouldBeQuiet(paused: false, bonded: true))
    }

    /// No peripheral yet: pausing and resuming only records the intent and logs it, without touching a link.
    func testPauseWithoutALinkIsLoggedAndHarmless() {
        let live = LiveState()
        let ble = BLEManager(state: live, deviceId: "test-whoop")
        ble.setStandardHRPaused(true)
        ble.setStandardHRPaused(true)   // no edge: no second line
        ble.setStandardHRPaused(false)
        let lines = live.log.filter { $0.contains("Standard HR") }
        XCTAssertEqual(lines.count, 2, "\(lines)")
    }
}
