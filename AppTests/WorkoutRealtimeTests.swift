import XCTest
import WhoopProtocol
@testable import NoopLite

/// A workout keeps TOGGLE_REALTIME_HR armed (HR + R-R with the phone locked) even with Continuous sync
/// off, and never disarms a stream another intent still wants.
@MainActor
final class WorkoutRealtimeTests: XCTestCase {
    /// Layout of a 5/MG command frame: 8 header bytes, then type, seq, command, payload.
    private static let commandIndex = 10
    private static let payloadIndex = 11

    /// Defaults `continuousCaptureWantsNow()` reads; cleared so a leftover value can't change the want.
    private static let scheduleKeys = ["noopContinuousHrvOvernightOnly",
                                       ContinuousHrvSchedule.quietStartKey, ContinuousHrvSchedule.quietEndKey]

    override func setUp() {
        super.setUp()
        Self.scheduleKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
    }

    override func tearDown() {
        Self.scheduleKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        super.tearDown()
    }

    private func makeLink() -> (BLEManager, FakeStrap) {
        let ble = BLEManager(state: LiveState(), deviceId: "test-whoop")
        let strap = FakeStrap(offload: [])
        strap.attach(to: ble)
        return (ble, strap)
    }

    /// First payload byte of every TOGGLE_REALTIME_HR the strap was sent, in order.
    private func toggles(_ strap: FakeStrap) -> [UInt8] {
        strap.written.compactMap { frame in
            guard frame.count > Self.payloadIndex,
                  frame[Self.commandIndex] == WhoopCommand.toggleRealtimeHR.rawValue else { return nil }
            XCTAssertEqual(parseFrame(frame, family: .whoop5).crcOK, true)
            return frame[Self.payloadIndex]
        }
    }

    func testWorkoutArmsRealtimeWithContinuousSyncOff() {
        let (ble, strap) = makeLink()
        ble.setKeepRealtimeForData(false)
        ble.setWorkoutWantsRealtime(true)
        XCTAssertEqual(toggles(strap), [1])
    }

    func testWorkoutIntentSurvivesAReconnectAndIsSentAgain() {
        let (ble, strap) = makeLink()
        ble.setWorkoutWantsRealtime(true)
        XCTAssertEqual(toggles(strap), [1])
        ble.detachTransportForTesting()
        strap.attach(to: ble)
        XCTAssertTrue(ble.realtimeWantForTesting, "the post-bond arm re-derives the want from the workout intent")
        ble.setWorkoutWantsRealtime(false)
        XCTAssertFalse(ble.realtimeWantForTesting, "with continuous capture off, releasing the workout drops the want")
    }

    func testEndingTheWorkoutDisarms() {
        let (ble, strap) = makeLink()
        ble.setWorkoutWantsRealtime(true)
        ble.setWorkoutWantsRealtime(false)
        XCTAssertEqual(toggles(strap), [1, 0])
    }

    func testContinuousCaptureKeepsTheStreamWhenTheWorkoutEnds() {
        let (ble, strap) = makeLink()
        ble.setKeepRealtimeForData(true)
        ble.setWorkoutWantsRealtime(true)
        ble.setWorkoutWantsRealtime(false)
        XCTAssertFalse(toggles(strap).contains(0), "continuous capture still wants the stream")
    }

    // MARK: - Workout buzz on the wire

    /// Every cmd-0x13 (maverick haptics) frame the strap was sent: CRC-checked, returned as its body.
    private func hapticBodies(_ strap: FakeStrap) -> [[UInt8]] {
        strap.written.compactMap { frame in
            guard frame.count > Self.commandIndex,
                  frame[Self.commandIndex] == MaverickHaptics.runHapticPatternCommand else { return nil }
            XCTAssertEqual(parseFrame(frame, family: .whoop5).crcOK, true)
            return Array(frame[Self.payloadIndex..<(Self.payloadIndex + MaverickHaptics.notificationBuzz(loops: 1).count)])
        }
    }

    func testRestEndBuzzReachesTheStrapAsOneHapticsFrame() {
        let (ble, strap) = makeLink()
        ble.buzzStrap(loops: WorkoutRecorder.restEndBuzzPulses, source: "Workout")
        let bodies = hapticBodies(strap)
        XCTAssertEqual(bodies, [MaverickHaptics.notificationBuzz(loops: WorkoutRecorder.restEndBuzzPulses)])
        XCTAssertEqual(bodies.first?.last, UInt8(WorkoutRecorder.restEndBuzzPulses - 1), "overallLoop counts repeats after the first")
    }

    func testOversizedBuzzIsCappedBeforeTheStrapSeesIt() {
        let (ble, strap) = makeLink()
        ble.buzzStrap(loops: 99)
        let bodies = hapticBodies(strap)
        XCTAssertEqual(bodies, [MaverickHaptics.notificationBuzz(loops: StrapProbe.maxBuzzLoops)])
        XCTAssertEqual(bodies.first?.last, UInt8(StrapProbe.maxBuzzLoops - 1))
    }
}
