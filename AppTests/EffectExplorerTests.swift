import XCTest
import WhoopProtocol
@testable import NoopLite

/// Effects explorer over the transport seam: exact frames for play and for arm-as-alarm.
@MainActor
final class EffectExplorerTests: XCTestCase {
    // Frame = 8-byte header + [type, seq, cmd] + payload (+ pad), so the payload starts at byte 11.
    private static let payloadStart = 11
    private static let nowSeconds: TimeInterval = 1_700_000_037.4
    private let row: [HapticStep] = [.effect(47), .pause(ms: 240), .effect(14)]

    private func makeManager() async throws -> BLEManager {
        let (store, dir) = try await makeTempStore()
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let ble = BLEManager(state: LiveState(), deviceId: "test-whoop")
        await ble.attachStore(store)
        return ble
    }

    func testPlayWritesTheExactCustomBodyUnderCmd0x13() async throws {
        let ble = try await makeManager()
        let strap = FakeStrap(offload: [])
        strap.attach(to: ble)

        ble.playCustomHaptic(row)

        XCTAssertEqual(strap.written.count, 1)
        let frame = try XCTUnwrap(strap.written.first)
        let expected = MaverickHaptics.customBuzz(steps: row)
        XCTAssertEqual(expected, [0x01, 47, 152, 14, 0, 0, 0, 0, 0, 0x00, 0x00, 0x00])
        XCTAssertEqual(Array(frame[Self.payloadStart..<(Self.payloadStart + expected.count)]), expected)
        XCTAssertEqual(frame[Self.payloadStart - 1], MaverickHaptics.runHapticPatternCommand)
    }

    func testPlayFiveTimesWritesOverallLoopFour() async throws {
        let ble = try await makeManager()
        let strap = FakeStrap(offload: [])
        strap.attach(to: ble)

        ble.playCustomHaptic(row, plays: 5)

        let frame = try XCTUnwrap(strap.written.first)
        // Repeating rows get the 10 ms lead-in (129) and the 300 ms gap between rounds (158).
        let expected: [UInt8] = [0x01, 129, 47, 152, 14, 158, 0, 0, 0, 0x00, 0x00, 0x04]
        XCTAssertEqual(Array(frame[Self.payloadStart..<(Self.payloadStart + expected.count)]), expected)
    }

    func testArmWithLoopWritesRepeats7Duration30() async throws {
        let ble = try await makeManager()
        let strap = FakeStrap(offload: [])
        strap.attach(to: ble)
        let step = StrapProbe.effectAlarmStep(row, loops: true, now: Date(timeIntervalSince1970: Self.nowSeconds))

        ble.armStrapAlarmSlot(step.slotId, at: step.fireAt, pattern: step.pattern, label: step.label)

        let set = try XCTUnwrap(zip(strap.commandNames, strap.written).first { $0.0.contains("SET_ALARM") }).1
        XCTAssertEqual(Array(set[(Self.payloadStart + 8)..<(Self.payloadStart + 13)]), [129, 47, 152, 14, 158])
        XCTAssertEqual(set[Self.payloadStart + 18], 7)
        XCTAssertEqual(set[Self.payloadStart + 19], 30)
    }

    func testArmAsAlarmDisablesAllThenArmsSlot6TwoFullMinutesOut() async throws {
        let ble = try await makeManager()
        let strap = FakeStrap(offload: [])
        strap.attach(to: ble)
        let now = Date(timeIntervalSince1970: Self.nowSeconds)
        let step = StrapProbe.effectAlarmStep(row, now: now)

        ble.disableStrapAlarm()
        ble.armStrapAlarmSlot(step.slotId, at: step.fireAt, pattern: step.pattern, label: step.label)

        let alarm = zip(strap.commandNames, strap.written).filter { $0.0.contains("ALARM") }
        let disable = try XCTUnwrap(alarm.first)
        XCTAssertTrue(disable.0.contains("DISABLE"), "disable-all must come first")
        let disableBody = AlarmPayload.disableRev2()
        XCTAssertEqual(Array(disable.1[Self.payloadStart..<(Self.payloadStart + disableBody.count)]), disableBody)
        let set = try XCTUnwrap(alarm.first { $0.0.contains("SET_ALARM") }).1
        // 1_700_000_037.4 + 120 s rounds up to 1_700_000_158 whole seconds.
        let expected = AlarmPayload.setAlarmRev4(wakeEpochMs: 1_700_000_158_000, alarmId: 6,
                                                 pattern: .custom(steps: row))
        XCTAssertEqual(Array(set[Self.payloadStart..<(Self.payloadStart + expected.count)]), expected)
        XCTAssertEqual(Array(expected[8..<20]), [47, 152, 14, 0, 0, 0, 0, 0, 0, 0, 0, 30])
        XCTAssertEqual(expected.count, 20)
        XCTAssertEqual(step.slotId, 6)
    }
}
