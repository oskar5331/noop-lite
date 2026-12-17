import XCTest
import WhoopProtocol
@testable import NoopLite

/// The alarm list over the transport seam: the exact frames a rewrite puts on the wire.
@MainActor
final class AlarmListWriteTests: XCTestCase {
    // Frame = 8-byte header + [type, seq, cmd] + payload (+ pad), so the payload starts at byte 11.
    private static let payloadStart = 11

    func testTwoAlarmsWriteDisableThenSlotsOneAndTwo() async throws {
        let (store, dir) = try await makeTempStore()
        // bypass: best-effort removal of a temp dir; a leftover costs nothing.
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let ble = BLEManager(state: LiveState(), deviceId: "test-whoop")
        await ble.attachStore(store)
        let strap = FakeStrap(offload: [])
        strap.attach(to: ble)

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .current
        let now = Date(timeIntervalSince1970: 1_700_000_000)   // 2023-11-14 22:13:20 UTC
        let early = StrapAlarm(minutes: 6 * 60 + 30, weekdays: [], label: "Early")
        let late = StrapAlarm(minutes: 8 * 60, weekdays: [], label: "Late")
        let plan = AlarmPlanner.plan(alarms: [late, early], now: now, calendar: utc)
        XCTAssertEqual(plan.slots.map(\.slotId), [1, 2])

        ble.loadAlarmSlots(plan)

        let alarm = zip(strap.commandNames, strap.written).filter { $0.0.contains("ALARM") }
        XCTAssertEqual(alarm.count, 3)
        XCTAssertTrue(alarm[0].0.contains("DISABLE"))
        let disable = AlarmPayload.disableRev2()
        XCTAssertEqual(Array(alarm[0].1[Self.payloadStart..<(Self.payloadStart + disable.count)]), disable)
        for (index, slot) in plan.slots.enumerated() {
            let frame = alarm[index + 1]
            XCTAssertTrue(frame.0.contains("SET_ALARM"))
            let expected = AlarmPayload.setAlarmRev4(
                wakeEpochMs: Int64(slot.occurrence.fireAt.timeIntervalSince1970 * 1000),
                alarmId: slot.slotId, pattern: .standard)
            XCTAssertEqual(Array(frame.1[Self.payloadStart..<(Self.payloadStart + expected.count)]), expected)
            XCTAssertEqual(frame.1[Self.payloadStart + 1], slot.slotId)
            XCTAssertEqual(frame.1[Self.payloadStart + 18], 7, "repeats")
            XCTAssertEqual(frame.1[Self.payloadStart + 19], 30, "duration seconds")
        }
        // 06:30 UTC on 2023-11-15.
        XCTAssertEqual(plan.slots[0].occurrence.fireAt.timeIntervalSince1970, 1_700_029_800)
    }
}
