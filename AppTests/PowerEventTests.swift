import XCTest
import WhoopProtocol
@testable import NoopLite

/// Charger events have to reach the status line while a sync runs, too (field log 2026-12-30).
@MainActor
final class PowerEventTests: XCTestCase {
    private let time = 1_798_596_886
    private let packConnected: UInt8 = 21, packRemoved: UInt8 = 22, chargingOn: UInt8 = 7, packInfo: UInt8 = 109

    private func frame(_ event: UInt8, payload: [UInt8] = [0, 0, 0, 0], type: UInt8 = 48, after: Int = 0) -> [UInt8] {
        let t = (0..<4).map { UInt8(truncatingIfNeeded: (time + after) >> (8 * $0)) }
        return puffinCommandFrame(cmd: event, seq: 1, payload: [0] + t + [0, 0, UInt8(payload.count), 0] + payload, type: type)
    }

    private func makeRouter() -> (LiveState, FrameRouter) {
        let live = LiveState()
        let router = FrameRouter(state: live)
        router.family = .whoop5
        return (live, router)
    }

    func testTheChargerShowsDuringASync() {
        let (live, router) = makeRouter()
        router.dispatchLiveGestureIfFresh(frame: frame(packConnected), now: time + 2)
        XCTAssertEqual(live.charging, true)
        router.dispatchLiveGestureIfFresh(frame: frame(packRemoved), now: time + 2)
        XCTAssertEqual(live.charging, false)
        XCTAssertEqual(live.log.filter { $0.contains("Charger: ") }.count, 2, "\(live.log)")
    }

    func testReplayedHistoryDoesNotMoveIt() {
        let (live, router) = makeRouter()
        router.dispatchLiveGestureIfFresh(frame: frame(chargingOn), now: time + 600)
        XCTAssertNil(live.charging)
    }

    func testAReplayDoesNotUndoANewerEvent() {
        let (live, router) = makeRouter()
        router.handle(frame: frame(chargingOn))
        router.handle(frame: frame(packRemoved, after: 20))
        router.dispatchLiveGestureIfFresh(frame: frame(chargingOn), now: time + 30)
        XCTAssertEqual(live.charging, false)
        router.handle(frame: frame(chargingOn, after: -3600))
        XCTAssertEqual(live.charging, true, "the strap's clock was ahead and got corrected")
        router.handle(frame: frame(packRemoved, after: -3590))
        XCTAssertEqual(live.charging, false)
        live.clearBiometrics()
        router.handle(frame: frame(chargingOn))
        XCTAssertEqual(live.charging, true, "a new link starts over")
    }

    func testTheChargerStillShowsOutsideASync() {
        let (live, router) = makeRouter()
        router.handle(frame: frame(chargingOn))
        XCTAssertEqual(live.charging, true)
    }

    func testPackChargeDuringASyncAndGoneOnRemoval() {
        let (live, router) = makeRouter()
        let soc: [UInt8] = [0xE5, 0x02]   // 74.1 %
        // The record starts with its present flag; address and serial stay zero here.
        let record: [UInt8] = [1] + [UInt8](repeating: 0, count: 22) + soc
        let info = frame(packInfo, payload: record)
        router.dispatchLiveGestureIfFresh(frame: info, now: time)
        XCTAssertEqual(live.packSocPct ?? 0, 74.1, accuracy: 0.01)
        XCTAssertNil(live.charging, "an attached pack is not proof of charging")
        router.dispatchLiveGestureIfFresh(frame: frame(packRemoved), now: time)
        XCTAssertNil(live.packSocPct)
    }

    func testAPackMessageAnswersOnlyWhileNothingElseHas() {
        let (live, router) = makeRouter()
        let relay = frame(2, payload: [1, 0x87, 0x02, 0], type: 54)
        router.handlePackRelay(relay, now: time + 600)
        XCTAssertNil(live.charging, "old message")
        router.handlePackRelay(relay, now: time)
        XCTAssertEqual(live.charging, true)
        router.handlePackRelay(relay, now: time)
        XCTAssertEqual(live.log.filter { $0.contains("Pack: charge report 01870200") }.count, 1, "\(live.log)")

        live.charging = false
        router.handlePackRelay(relay, now: time)
        XCTAssertEqual(live.charging, false, "the strap's own gauge wins")
    }
}
