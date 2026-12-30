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

    private func report(_ tenths: Int, after: Int) -> [UInt8] {
        frame(2, payload: [1, UInt8(tenths & 0xFF), UInt8(tenths >> 8), 0], type: 54, after: after)
    }

    /// The strap's gauge with its charging bit at 0, as in the field log.
    private func gaugeSaysNo(after: Int) -> [UInt8] {
        frame(3, payload: [2, 0x52, 0x03, 0, 0, 0xC1, 0x10, 0, 0, 0, 0, 0, 0, 0, 0, 0], after: after)
    }

    private func clock(_ after: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(time + after)) }

    private func gauge(_ router: FrameRouter, after: Int) {
        let raw = gaugeSaysNo(after: after)
        router.handlePowerEvent("BATTERY_LEVEL(3)", parsed: parseFrame(raw, family: .whoop5), frame: raw, now: clock(after))
    }

    /// Field log 2026-12-30: the bolt came on with a pack message and went off 8 s later.
    func testTheGaugeDoesNotSwitchTheBoltOffWhileThePackCharges() {
        let (live, router) = makeRouter()
        XCTAssertEqual(parseFrame(gaugeSaysNo(after: 0), family: .whoop5).parsed["battery_charging"]?.intValue, 0)
        gauge(router, after: 0)
        XCTAssertEqual(live.charging, false, "no pack: the gauge decides")
        for step in 0..<40 {
            router.handlePackRelay(report(220 - step, after: 10 * step + 1), now: clock(10 * step + 1))
            gauge(router, after: 10 * step + 9)
            XCTAssertEqual(live.charging, true, "step \(step)")
        }
        XCTAssertEqual(live.packSocPct ?? 0, 18.1, accuracy: 0.01)
        XCTAssertEqual(live.log.filter { $0.contains("Charger: ") }.count, 3, "off, on, one dispute: \(live.log)")
    }

    func testAPackThatIsOnlyAttachedDoesNotHoldTheBolt() {
        let (live, router) = makeRouter()
        for second in stride(from: 0, through: 300, by: 10) {
            router.handlePackRelay(report(12, after: second), now: clock(second))
        }
        gauge(router, after: 301)
        XCTAssertEqual(live.charging, false)
    }

    func testRemovalEndsItAtOnceAndALateMessageDoesNotUndoIt() {
        let (live, router) = makeRouter()
        router.handlePackRelay(report(220, after: 0), now: clock(0))
        let raw = frame(packRemoved, after: 5)
        router.handlePowerEvent("BATTERY_PACK_REMOVED(22)", parsed: parseFrame(raw, family: .whoop5), frame: raw, now: clock(5))
        router.handlePackRelay(report(219, after: 4), now: clock(6))
        XCTAssertEqual(live.charging, false)
        XCTAssertNil(live.packSocPct)
    }

    /// Oskar, 2026-12-30: only restarting the app brought the bolt back.
    func testTheNextPackMessageBringsTheBoltBack() {
        let (live, router) = makeRouter()
        router.handlePackRelay(report(220, after: 0), now: clock(0))
        gauge(router, after: 70)
        XCTAssertEqual(live.charging, false, "no pack message for over a minute")
        router.handlePackRelay(report(208, after: 71), now: clock(71))
        XCTAssertEqual(live.charging, true)
    }

    func testAnIdlePackWhoseReadingWobblesDoesNotHoldTheBolt() {
        var watch = PackChargeWatch()
        for second in stride(from: 0, through: 1200, by: 10) {
            XCTAssertTrue(watch.heard(chargePct: second % 20 == 0 ? 31 : 31.1, at: clock(second)))
            XCTAssertEqual(watch.isCharging(now: clock(second)), second < 300, "\(second) s")
        }
    }

    func testTheGaugeWaitsForTheFirstPackMessage() {
        let (live, router) = makeRouter()
        let raw = frame(packConnected)
        router.handlePowerEvent("BATTERY_PACK_CONNECTED(21)", parsed: parseFrame(raw, family: .whoop5), frame: raw, now: clock(0))
        gauge(router, after: 8)
        XCTAssertEqual(live.charging, true)
        gauge(router, after: 61)
        XCTAssertEqual(live.charging, false, "no pack message came")
    }

    func testChargingOffAloneStillClearsThePackLater() async throws {
        let (live, router) = makeRouter()
        router.handlePackRelay(report(220, after: 0), now: clock(0))
        let raw = frame(8, after: 5)
        router.handlePowerEvent("CHARGING_OFF(8)", parsed: parseFrame(raw, family: .whoop5), frame: raw, now: clock(5))
        XCTAssertEqual(live.charging, false)
        XCTAssertNotNil(live.packSocPct, "the pack is still on")
        router.checkPackSilence(after: 0.01, heardAt: clock(0))
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertNil(live.packSocPct)
    }

    func testASilenceCheckFromTheLastLinkDoesNothing() async throws {
        let (live, router) = makeRouter()
        router.handlePackRelay(report(220, after: 0), now: clock(0))
        router.checkPackSilence(after: 0.01, heardAt: clock(0))
        live.clearBiometrics()
        router.handlePackRelay(report(219, after: 9), now: clock(9))
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(live.charging, true)
    }

    func testASilentPackEndsItWithoutARemovalEvent() {
        let (live, router) = makeRouter()
        router.handlePackRelay(report(220, after: 0), now: clock(0))
        XCTAssertFalse(live.packWatch.isCharging(now: clock(60)))
        router.packFellSilent()
        XCTAssertEqual(live.charging, false)
        XCTAssertNil(live.packSocPct)
    }

    func testAnOldPackMessageIsIgnored() {
        let (live, router) = makeRouter()
        router.handlePackRelay(report(220, after: 0), now: clock(600))
        XCTAssertNil(live.charging)
    }
}
