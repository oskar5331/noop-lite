import XCTest
import CoreBluetooth
import WhoopProtocol
import WhoopStore
@testable import NoopLite

/// End-to-end over the transport seam: recorded WHOOP 5.0 frames in → BLEManager framing / routing /
/// backfill → rows in a real (temp) WhoopStore, with no strap and no CoreBluetooth link.
@MainActor
final class FakeStrapTests: XCTestCase {
    private func makeManager() async throws -> (BLEManager, LiveState, WhoopStore) {
        let (store, dir) = try await makeTempStore()
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let live = LiveState()
        let ble = BLEManager(state: live, deviceId: "test-whoop")
        await ble.attachStore(store)
        // attachStore adopts the registry's active device id (the seeded "my-whoop"), exactly as the
        // app does, so reads below use `ble.deviceId` rather than the init argument.
        return (ble, live, store)
    }

    private func offload() throws -> [CapturedFrame] { try CapturedFrame.load("whoop5_offload") }

    func testFixtureSplitsIntoTwoChunksWithStartAndComplete() throws {
        let strap = FakeStrap(offload: try offload())
        XCTAssertEqual(strap.chunkCount, 2)
    }

    func testStandardHeartRateNotificationsAreStored() async throws {
        let (ble, live, store) = try await makeManager()
        let strap = FakeStrap(offload: [])
        strap.attach(to: ble)
        // Real WHOOP 5 0x2A37 payloads from the paired capture (HR + R-R words).
        let capture = try JSONSerialization.jsonObject(
            with: Data(contentsOf: XCTUnwrap(Bundle(for: FakeStrap.self).url(forResource: "whoop5_rr_paired_capture",
                                                                             withExtension: "json")))) as? [String: Any]
        let cases = try XCTUnwrap(capture?["cases"] as? [[String: Any]])
        let standard = cases.compactMap { $0["standard_hex"] as? String }
        XCTAssertFalse(standard.isEmpty)
        for hex in standard {
            strap.deliver(CapturedFrame(hex: hex, char: "2A37", ts_ms: nil))
        }
        XCTAssertNotNil(live.heartRate, "a standard HR notification must reach the live state")
        await ble.flushStandardHRForLifecycle(reason: .explicit)
        let now = Int(Date().timeIntervalSince1970)
        let rows = try await store.hrSamples(deviceId: ble.deviceId, from: now - 60, to: now + 60, limit: 100)
        XCTAssertFalse(rows.isEmpty, "live standard-HR samples must be persisted")
    }

    func testBackfillOverRecordedHistoryAdvancesTheCursorAndStoresRows() async throws {
        let (ble, live, store) = try await makeManager()
        let strap = FakeStrap(offload: try offload())
        strap.attach(to: ble)

        XCTAssertTrue(ble.beginBackfillForTesting())
        XCTAssertTrue(live.backfilling)
        let finished = await waitUntil { !ble.isBackfillingForTesting }
        XCTAssertTrue(finished, "the offload must reach HISTORY_COMPLETE")

        XCTAssertEqual(strap.ackedChunks, 2, "both HISTORY_ENDs must be acked")
        XCTAssertEqual(strap.commandNames.filter { $0.hasPrefix("HISTORICAL_DATA_RESULT") }.count, 2)
        let cursor = try await store.cursor("strap_trim")
        XCTAssertEqual(cursor, 112_193 + 16, "the cursor must sit at the last acked trim")
        let hr = try await store.hrSamples(deviceId: ble.deviceId, from: 0, to: Int.max / 2, limit: 1000)
        XCTAssertGreaterThanOrEqual(hr.count, 3, "the worn records' heart rates must be stored")
        XCTAssertNotNil(live.lastSyncedAt, "a completed offload stamps the last sync")
    }

    func testDroppedLinkMidBackfillResumesFromTheLastAckedChunk() async throws {
        let (ble, live, store) = try await makeManager()
        let strap = FakeStrap(offload: try offload())
        strap.dropDuringChunk = 1
        var dropped = false
        strap.onDropped = { dropped = true }
        strap.attach(to: ble)

        XCTAssertTrue(ble.beginBackfillForTesting())
        let reachedDrop = await waitUntil { dropped && strap.ackedChunks == 1 }
        XCTAssertTrue(reachedDrop)
        // Let the queued records drain, then lose the link before chunk 2's HISTORY_END.
        _ = await waitUntil(timeout: 1) { false }
        ble.detachTransportForTesting()
        XCTAssertFalse(live.backfilling)
        let cursorAfterDrop = try await store.cursor("strap_trim")
        XCTAssertEqual(cursorAfterDrop, 112_193, "only the first chunk was acked before the drop")

        // Reconnect: a fresh session resumes with the un-acked chunk and completes.
        strap.attach(to: ble)
        XCTAssertTrue(ble.beginBackfillForTesting())
        let finished = await waitUntil { !ble.isBackfillingForTesting }
        XCTAssertTrue(finished)
        XCTAssertEqual(strap.ackedChunks, 2)
        let cursor = try await store.cursor("strap_trim")
        XCTAssertEqual(cursor, 112_193 + 16)
        let hr = try await store.hrSamples(deviceId: ble.deviceId, from: 0, to: Int.max / 2, limit: 1000)
        XCTAssertEqual(Set(hr.map(\.ts)).count, hr.count, "re-sent records must not duplicate rows")
        XCTAssertGreaterThanOrEqual(hr.count, 3)
    }

    func testSixSlotsPlanArmsEverySlotAfterADisableAll() async throws {
        let frames = try await armSlotTest(.sixSlots)
        XCTAssertEqual(frames.map { $0[12] }, [1, 2, 3, 4, 5, 6])
    }

    func testPatternsPlanSendsTheCrescendoByteOnlyForSlot3() async throws {
        let frames = try await armSlotTest(.patterns)
        XCTAssertEqual(frames.map { $0[12] }, [2, 3, 4, 5])
        let crescendoOffset = Self.payloadStart + 20
        XCTAssertEqual(frames[1][crescendoOffset], AlarmPayload.alarmCrescendoOn)
    }

    // Frame = 8-byte header + [type, seq, cmd] + payload (+ pad), so the payload starts at byte 11.
    private static let payloadStart = 11

    /// Sends disable-all then every step of `kind`'s plan through a FakeStrap; asserts the exact frames and
    /// returns the SET_ALARM_TIME frames in send order.
    private func armSlotTest(_ kind: AlarmSlotTestKind) async throws -> [[UInt8]] {
        let (ble, _, _) = try await makeManager()
        let strap = FakeStrap(offload: [])
        strap.attach(to: ble)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .current
        let plan = AlarmSlotTestPlan.make(kind, now: Date(timeIntervalSince1970: 1_700_000_037), calendar: utc)

        ble.disableStrapAlarm()
        for step in plan.steps {
            ble.armStrapAlarmSlot(step.slotId, at: step.fireAt, pattern: step.pattern, label: step.label)
        }

        let alarm = zip(strap.commandNames, strap.written).filter { $0.0.contains("ALARM") }
        XCTAssertEqual(alarm.count, 1 + plan.steps.count)
        XCTAssertTrue(alarm[0].0.contains("DISABLE"), "disable-all must come first")
        let disable = AlarmPayload.disableRev2()
        XCTAssertEqual(Array(alarm[0].1[Self.payloadStart..<(Self.payloadStart + disable.count)]), disable)
        let frames = alarm.dropFirst().filter { $0.0.contains("SET_ALARM") }.map(\.1)
        XCTAssertEqual(frames.count, plan.steps.count)
        for (step, frame) in zip(plan.steps, frames) {
            let expected = AlarmPayload.setAlarmRev4(wakeEpochMs: Int64(step.fireAt.timeIntervalSince1970) * 1000,
                                                     alarmId: step.slotId, pattern: step.pattern)
            XCTAssertEqual(Array(frame[Self.payloadStart..<(Self.payloadStart + expected.count)]), expected)
        }
        return frames
    }
}
