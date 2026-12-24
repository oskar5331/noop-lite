import XCTest
import WhoopProtocol
@testable import NoopLite

/// The alarm list over the transport seam: the exact frames a rewrite puts on the wire.
@MainActor
final class AlarmListWriteTests: XCTestCase {
    // Frame = 8-byte header + [type, seq, cmd] + payload (+ pad), so the payload starts at byte 11.
    private static let payloadStart = 11

    /// Two one-off alarms, planned from a fixed time.
    private func twoAlarmPlan() -> AlarmSlotPlan {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .current
        let now = Date(timeIntervalSince1970: 1_700_000_000)   // 2023-11-14 22:13:20 UTC
        let early = StrapAlarm(minutes: 6 * 60 + 30, weekdays: [], label: "Early")
        let late = StrapAlarm(minutes: 8 * 60, weekdays: [], label: "Late")
        return AlarmPlanner.plan(alarms: [late, early], now: now, calendar: utc)
    }

    private func makeAttachedStrap() async throws -> (BLEManager, FakeStrap) {
        let (store, dir) = try await makeTempStore()
        // bypass: best-effort removal of a temp dir; a leftover costs nothing.
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let ble = BLEManager(state: LiveState(), deviceId: "test-whoop")
        await ble.attachStore(store)
        let strap = FakeStrap(offload: [])
        strap.attach(to: ble)
        return (ble, strap)
    }

    func testTwoAlarmsWriteDisableThenSlotsOneAndTwo() async throws {
        let (ble, strap) = try await makeAttachedStrap()
        let plan = twoAlarmPlan()
        XCTAssertEqual(plan.slots.map(\.slotId), [1, 2])

        ble.loadAlarmSlots(plan)

        let alarm = zip(strap.commandNames, strap.written).filter { $0.0.contains("ALARM") }
        XCTAssertEqual(alarm.count, 3)
        let acknowledged = zip(strap.commandNames, strap.writtenWithResponse).filter { $0.0.contains("ALARM") }
        XCTAssertEqual(acknowledged.map(\.1), [true, true, true])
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

    func testEveryAcknowledgementConfirmsTheBurst() async throws {
        let (ble, _) = try await makeAttachedStrap()
        var outcomes: [AlarmWriteOutcome] = []
        ble.onAlarmWriteOutcome = { outcomes.append($0) }

        let batch = ble.loadAlarmSlots(twoAlarmPlan())
        ble.ingestWriteCompletion(error: nil)
        ble.ingestWriteCompletion(error: nil)
        XCTAssertEqual(outcomes, [])
        ble.ingestWriteCompletion(error: nil)

        XCTAssertEqual(outcomes, [.confirmed(batch: batch, count: 3)])
    }

    func testOneWriteErrorFailsTheBurst() async throws {
        let (ble, _) = try await makeAttachedStrap()
        var outcomes: [AlarmWriteOutcome] = []
        ble.onAlarmWriteOutcome = { outcomes.append($0) }

        let batch = ble.loadAlarmSlots(twoAlarmPlan())
        ble.ingestWriteCompletion(error: nil)
        ble.ingestWriteCompletion(error: "lost")
        ble.ingestWriteCompletion(error: nil)

        XCTAssertEqual(outcomes, [.failed(batch: batch, reason: "lost")])
    }

    func testDisconnectMidBurstFailsIt() async throws {
        let (ble, _) = try await makeAttachedStrap()
        var outcomes: [AlarmWriteOutcome] = []
        ble.onAlarmWriteOutcome = { outcomes.append($0) }

        let batch = ble.loadAlarmSlots(twoAlarmPlan())
        ble.detachTransportForTesting()

        XCTAssertEqual(outcomes, [.failed(batch: batch, reason: "disconnected")])
    }

    func testNotConnectedFailsTheBurstWithoutWaiting() async throws {
        let (ble, strap) = try await makeAttachedStrap()
        ble.detachTransportForTesting()
        var outcomes: [AlarmWriteOutcome] = []
        ble.onAlarmWriteOutcome = { outcomes.append($0) }

        let batch = ble.loadAlarmSlots(twoAlarmPlan())
        let reported = await waitUntil { !outcomes.isEmpty }

        XCTAssertTrue(reported)
        XCTAssertEqual(outcomes, [.failed(batch: batch, reason: "strap not connected")])
        XCTAssertTrue(strap.written.isEmpty)
    }

    /// The real burst's failure reaches the pure state the card is drawn from.
    func testALostLinkLeavesTheWriteFailed() async throws {
        let (ble, _) = try await makeAttachedStrap()
        var confirmation = AlarmWriteConfirmation()
        var resolution: AlarmWriteResolution?
        ble.onAlarmWriteOutcome = { resolution = confirmation.resolve($0, confirmBuzz: true) }

        let batch = ble.loadAlarmSlots(twoAlarmPlan())
        confirmation.sent(batch: batch, trigger: .manual, now: Date(timeIntervalSince1970: 1_700_000_000))
        ble.detachTransportForTesting()

        XCTAssertEqual(resolution, .failed(reason: "disconnected"))
        XCTAssertEqual(confirmation.state, .failed(reason: "disconnected"))
    }

    /// Upstream #1635: alarm acks must never reach the CLIENT_HELLO bond gate, so before the encrypted bond the
    /// burst goes out unacknowledged, exactly as before, and fails rather than waiting for acks that never come.
    func testBeforeTheEncryptedBondTheBurstIsUnacknowledgedAndFails() async throws {
        let (ble, strap) = try await makeAttachedStrap()
        ble.state.encryptedBond = false
        var outcomes: [AlarmWriteOutcome] = []
        ble.onAlarmWriteOutcome = { outcomes.append($0) }

        let batch = ble.loadAlarmSlots(twoAlarmPlan())
        let reported = await waitUntil { !outcomes.isEmpty }

        let alarmWrites = zip(strap.commandNames, strap.writtenWithResponse).filter { $0.0.contains("ALARM") }
        XCTAssertEqual(alarmWrites.count, 3)
        XCTAssertEqual(alarmWrites.map(\.1), [false, false, false])
        XCTAssertTrue(reported)
        XCTAssertEqual(outcomes, [.failed(batch: batch, reason: "strap not fully paired")])
    }
}
