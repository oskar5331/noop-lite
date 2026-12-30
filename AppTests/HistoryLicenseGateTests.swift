import XCTest
import WhoopProtocol
@testable import NoopLite

final class HistoryLicenseGateTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_600_000)
    private let locked = HistoryLicense(state: .locked, secondsLeft: 0)
    private let valid = HistoryLicense(state: .valid, secondsLeft: 86_400)

    func testOnlyAClearLockStopsHistory() {
        var gate = HistoryLicenseGate()
        XCTAssertTrue(gate.allowsHistory(now: now), "no answer yet")
        XCTAssertFalse(gate.answered(HistoryLicense(state: .undetermined, secondsLeft: nil), at: now))
        XCTAssertTrue(gate.allowsHistory(now: now))
        XCTAssertFalse(gate.answered(locked, at: now))
        XCTAssertFalse(gate.allowsHistory(now: now))
        XCTAssertTrue(gate.answered(valid, at: now), "unlocked")
        XCTAssertTrue(gate.allowsHistory(now: now))
        XCTAssertFalse(gate.answered(valid, at: now), "was not locked")
    }

    func testAnOldLockRunsOut() {
        var gate = HistoryLicenseGate()
        _ = gate.answered(locked, at: now)
        XCTAssertFalse(gate.allowsHistory(now: now + 3 * 86_400 - 1))
        XCTAssertTrue(gate.allowsHistory(now: now + 3 * 86_400))
        XCTAssertTrue(gate.allowsHistory(now: now - 60), "phone clock set back")
    }

    func testAsksOnceADay() {
        var gate = HistoryLicenseGate()
        XCTAssertTrue(gate.shouldAsk(now: now))
        gate.asked(at: now)
        XCTAssertFalse(gate.shouldAsk(now: now + 3599))
        XCTAssertTrue(gate.shouldAsk(now: now + 3600), "no answer came")
        _ = gate.answered(nil, at: now)
        XCTAssertFalse(gate.shouldAsk(now: now + 86_399), "a refusal is an answer")
        XCTAssertTrue(gate.shouldAsk(now: now + 86_400))
    }

    func testTheAnswerSurvivesARelaunch() throws {
        let suite = "HistoryLicenseGateTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = HistoryLicenseStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        var gate = HistoryLicenseGate()
        gate.asked(at: now)
        _ = gate.answered(locked, at: now)
        store.save(gate, "strap")
        XCTAssertEqual(store.load("strap"), gate)
        XCTAssertEqual(store.load("other"), HistoryLicenseGate())
        store.clear("strap")
        XCTAssertEqual(store.load("strap"), HistoryLicenseGate())
    }
}

/// The wiring in `BLEManager`: what a locked strap is still asked.
@MainActor
final class HistoryLicenseWiringTests: XCTestCase {
    private func makeAttachedStrap() async throws -> (BLEManager, LiveState, FakeStrap) {
        let (store, dir) = try await makeTempStore()
        // bypass: best-effort removal of a temp dir; a leftover costs nothing.
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let live = LiveState()
        let ble = BLEManager(state: live, deviceId: "test-whoop")
        await ble.attachStore(store)
        let strap = FakeStrap(offload: [])
        strap.attach(to: ble)
        return (ble, live, strap)
    }

    private func reply(status: UInt8) -> [UInt8] {
        var body = [UInt8](repeating: 0, count: 111)
        body[0] = 3
        body[103] = status
        return puffinCommandFrame(cmd: 145, seq: 7, payload: [1, 1] + body, type: 36)
    }

    private func deliver(_ frame: [UInt8], to strap: FakeStrap) {
        strap.deliver(CapturedFrame(hex: frame.map { String(format: "%02x", $0) }.joined(), char: nil, ts_ms: nil))
    }

    private func historyRequests(_ strap: FakeStrap) -> Int {
        strap.commandNames.filter { $0.hasPrefix("SEND_HISTORICAL_DATA") }.count
    }

    func testALockedStrapIsNotAskedForHistoryUntilItUnlocks() async throws {
        let (ble, live, strap) = try await makeAttachedStrap()
        ble.askHistoryLicenseIfDue()
        XCTAssertEqual(strap.written, [puffinCommandFrame(cmd: 145, seq: strap.written.first?[9] ?? 0, payload: [3])])

        deliver(reply(status: 0x40), to: strap)
        XCTAssertEqual(GlanceText.historyLicense(live.historyLicense), "Locked")
        ble.requestSync(.manual)
        XCTAssertEqual(strap.written.count, 1, "neither history nor another question")

        XCTAssertFalse(ble.historyRequestAllowed(now: Date().addingTimeInterval(HistoryLicenseGate.recheckSeconds)))
        XCTAssertEqual(strap.written.count, 2, "asked again the next day")
        XCTAssertEqual(historyRequests(strap), 0)

        ble.checkHistoryLicenseNow()
        XCTAssertEqual(live.historyLicense, .checking)
        XCTAssertEqual(strap.written.count, 3, "the button does not wait")
        deliver(reply(status: 0), to: strap)
        XCTAssertEqual(GlanceText.historyLicense(live.historyLicense), "Valid")
        XCTAssertTrue(ble.historyRequestAllowed())
    }

    func testAnUnpairedLinkIsNeverAsked() async throws {
        let (ble, live, strap) = try await makeAttachedStrap()
        XCTAssertTrue(ble.simulateLostPairing())
        ble.requestSync(.manual)
        ble.checkHistoryLicenseNow()
        ble.ackHistoricalChunk(trim: 1, endData: [0, 0, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(strap.written.count, 0)
        XCTAssertEqual(live.historyLicense, .unknown)
        ble.pairingRetrier.forget(strapId: "no-peripheral")
    }

    func testALateLockEndsTheSyncThatStartedBeforeIt() async throws {
        let (ble, live, strap) = try await makeAttachedStrap()
        XCTAssertTrue(ble.beginBackfillForTesting())
        deliver(reply(status: 0x40), to: strap)
        XCTAssertFalse(live.backfilling)
    }

    func testOnlyTheLicenseQuestionPassesTheSendList() async throws {
        let (ble, _, strap) = try await makeAttachedStrap()
        ble.send(.getHello, payload: [0])
        ble.send(.getHello, payload: [1])
        XCTAssertEqual(strap.written.count, 0)
    }

    func testForgettingTheStrapForgetsItsLock() async throws {
        let (ble, live, strap) = try await makeAttachedStrap()
        deliver(reply(status: 0x40), to: strap)
        ble.forgetDevice(nil)
        XCTAssertEqual(live.historyLicense, .unknown)
        XCTAssertTrue(ble.historyRequestAllowed())
    }
}
