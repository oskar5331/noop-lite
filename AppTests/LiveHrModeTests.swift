import XCTest
@testable import NoopLite

final class LiveHrModeTests: XCTestCase {
    private func defaults() throws -> UserDefaults {
        let name = "LiveHrModeTests-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: name))
        d.removePersistentDomain(forName: name)
        return d
    }

    func testDefaultIsAutoEvenWhenTheOldSwitchWasOn() throws {
        let d = try defaults()
        d.set(true, forKey: AppModel.continuousSyncKey)
        XCTAssertEqual(LiveHrMode.load(d), .auto)
    }

    func testStoredModeLoadsAndJunkFallsBackToAuto() throws {
        let d = try defaults()
        d.set("always", forKey: LiveHrMode.defaultsKey)
        XCTAssertEqual(LiveHrMode.load(d), .always)
        d.set("sometimes", forKey: LiveHrMode.defaultsKey)
        XCTAssertEqual(LiveHrMode.load(d), .auto)
    }

    func testOnlyAlwaysKeepsLiveHrInTheBackground() {
        XCTAssertTrue(LiveHrMode.always.keepsLiveInBackground)
        XCTAssertFalse(LiveHrMode.auto.keepsLiveInBackground)
    }

    func testAutoWantsLiveHrOnlyWhileOpenOrRecording() {
        XCTAssertFalse(LiveHrMode.auto.liveHrWanted(appActive: false, workoutRecording: false))
        XCTAssertTrue(LiveHrMode.auto.liveHrWanted(appActive: true, workoutRecording: false))
        XCTAssertTrue(LiveHrMode.auto.liveHrWanted(appActive: false, workoutRecording: true))
        XCTAssertTrue(LiveHrMode.always.liveHrWanted(appActive: false, workoutRecording: false))
    }
}
