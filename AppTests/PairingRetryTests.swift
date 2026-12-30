import XCTest
import WhoopProtocol
@testable import NoopLite

final class PairingRetryPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_500_000)

    private func history(_ attempts: Int, agoSeconds: TimeInterval) -> PairingRetryHistory {
        PairingRetryHistory(attempts: attempts, lastAttemptAt: now.addingTimeInterval(-agoSeconds))
    }

    func testFirstTryNeedsOnlyAGoodSignal() {
        let fresh = PairingRetryHistory()
        XCTAssertEqual(PairingRetryPolicy.decide(signalDbm: -80, history: fresh, now: now), .attempt)
        XCTAssertEqual(PairingRetryPolicy.decide(signalDbm: -81, history: fresh, now: now), .weakSignal)
        XCTAssertEqual(PairingRetryPolicy.decide(signalDbm: -99, history: fresh, now: now), .weakSignal)
    }

    func testWaitsGrowFrom15MinutesTo1HourTo6Hours() {
        for (attempts, wait) in [(1, 900), (2, 3600), (3, 21_600), (9, 21_600)] {
            XCTAssertEqual(PairingRetryPolicy.waitSeconds(history: history(attempts, agoSeconds: 0), now: now), wait)
            XCTAssertEqual(PairingRetryPolicy.decide(signalDbm: -50, history: history(attempts, agoSeconds: Double(wait) - 1), now: now),
                           .wait(secondsLeft: 1))
            XCTAssertEqual(PairingRetryPolicy.decide(signalDbm: -50, history: history(attempts, agoSeconds: Double(wait)), now: now), .attempt)
        }
    }

    func testAClockSetBackDoesNotBlockPairing() {
        XCTAssertEqual(PairingRetryPolicy.waitSeconds(history: history(3, agoSeconds: -86_400), now: now), 0)
    }

    func testARestoredLinkIsUnpairedOnlyWhenTheHelloIsOff() {
        XCTAssertTrue(PairingRetryPolicy.restoredLinkIsPaired(helloSuppressed: false))
        XCTAssertFalse(PairingRetryPolicy.restoredLinkIsPaired(helloSuppressed: true))
    }
}

@MainActor
final class PairingRetrierTests: XCTestCase {
    private var now = Date(timeIntervalSince1970: 1_798_500_000)
    private var hellos = 0
    private var signalReads = 0
    private var lines: [String] = []
    private var strapId: String? = "strap"

    private func makeDefaults() throws -> UserDefaults {
        let suite = "PairingRetryTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    private func makeRetrier(_ defaults: UserDefaults) -> PairingRetrier {
        let retrier = PairingRetrier(store: PairingRetryStore(defaults: defaults), clock: { [unowned self] in now })
        retrier.unpairedStrapId = { [unowned self] in strapId }
        retrier.readSignal = { [unowned self] in signalReads += 1 }
        retrier.sendHello = { [unowned self] in hellos += 1; return true }
        retrier.log = { [unowned self] in lines.append($0) }
        return retrier
    }

    func testWeakSignalNeverSendsAndLogsOnce() throws {
        let retrier = makeRetrier(try makeDefaults())
        retrier.start()
        for _ in 0..<3 { retrier.signalRead(-97); retrier.check() }
        XCTAssertEqual(hellos, 0)
        XCTAssertEqual(signalReads, 4)
        XCTAssertEqual(lines.count, 1)
        retrier.signalRead(-70)
        XCTAssertEqual(hellos, 1, "back in range")
    }

    func testAFailedTryWaitsAcrossLinksAndLaunches() throws {
        let defaults = try makeDefaults()
        let first = makeRetrier(defaults)
        first.start()
        first.signalRead(-60)
        XCTAssertTrue(first.attemptInFlight)
        first.linkEnded()
        XCTAssertTrue(lines.last?.contains("next try in 15 min") == true, "\(lines)")

        let relaunched = makeRetrier(defaults)
        relaunched.start()
        XCTAssertEqual(signalReads, 1, "no reading while waiting")
        now += 15 * 60
        relaunched.check()
        relaunched.signalRead(-60)
        XCTAssertEqual(hellos, 2)
        relaunched.linkEnded()
        XCTAssertTrue(lines.last?.contains("next try in 60 min") == true, "\(lines)")
    }

    func testPairingClearsTheWaitAndStops() throws {
        let retrier = makeRetrier(try makeDefaults())
        retrier.start()
        retrier.signalRead(-60)
        retrier.paired(strapId: "strap")
        XCTAssertFalse(retrier.isRunning)
        XCTAssertEqual(lines.last, "Pairing retry: paired again")
        retrier.start()
        retrier.signalRead(-60)
        XCTAssertEqual(hellos, 2, "a later loss starts fresh")
    }

    func testOnlyOneHelloAtATime() throws {
        let retrier = makeRetrier(try makeDefaults())
        retrier.start()
        retrier.signalRead(-60)
        XCTAssertFalse(retrier.check())
        retrier.signalRead(-60)
        XCTAssertEqual(hellos, 1)
    }

    func testAReadingItDidNotAskForIsIgnored() throws {
        let retrier = makeRetrier(try makeDefaults())
        retrier.start(checkNow: false)
        retrier.signalRead(-50)
        XCTAssertEqual(hellos, 0)
    }

    func testARefusalOnAConnectCountsAsATry() throws {
        let retrier = makeRetrier(try makeDefaults())
        retrier.refused(strapId: "strap")
        XCTAssertTrue(retrier.isRunning)
        XCTAssertFalse(retrier.check(), "waits first")
        now += 15 * 60
        XCTAssertTrue(retrier.check())
    }

    func testAPairedOrMissingLinkIsLeftAlone() throws {
        let retrier = makeRetrier(try makeDefaults())
        strapId = nil
        retrier.start()
        XCTAssertEqual(signalReads, 0)
    }
}

/// The wiring in `BLEManager`: which bytes go to the strap, and when.
@MainActor
final class PairingRetryWiringTests: XCTestCase {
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

    func testSimulatedLossSendsNothingThenOneHelloOnAGoodSignal() async throws {
        let (ble, live, strap) = try await makeAttachedStrap()
        XCTAssertTrue(ble.simulateLostPairing())
        XCTAssertFalse(live.encryptedBond)
        XCTAssertEqual(strap.written.count, 0)

        ble.pairingRetrier.check()
        ble.pairingRetrier.signalRead(-95)
        XCTAssertEqual(strap.written.count, 0, "weak signal")

        ble.pairingRetrier.check()
        ble.pairingRetrier.signalRead(-60)
        XCTAssertEqual(strap.written, [try XCTUnwrap(DeviceFamily.whoop5.clientHello)])
        XCTAssertEqual(strap.writtenWithResponse, [true])

        ble.pairingRetrier.check()
        ble.pairingRetrier.signalRead(-60)
        XCTAssertEqual(strap.written.count, 1, "one hello until it is answered")
        ble.pairingRetrier.forget(strapId: "no-peripheral")
    }

    func testSimulationEndsARunningSyncWithoutSendingAnything() async throws {
        let (ble, live, strap) = try await makeAttachedStrap()
        XCTAssertTrue(ble.beginBackfillForTesting())
        let sent = strap.written.count
        XCTAssertTrue(ble.simulateLostPairing())
        XCTAssertFalse(live.backfilling)
        XCTAssertEqual(strap.written.count, sent)
        ble.pairingRetrier.forget(strapId: "no-peripheral")
    }

    func testSimulationNeedsAPairedStrap() async throws {
        let (ble, _, _) = try await makeAttachedStrap()
        ble.detachTransportForTesting()
        XCTAssertFalse(ble.simulateLostPairing())
    }
}
