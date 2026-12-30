import XCTest
@testable import WhoopProtocol

/// Frames are built to the documented layout; no strap has been captured answering revision 3 yet.
final class HistoryLicenseTests: XCTestCase {
    private func reply(status: UInt8, seconds: UInt32, result: UInt8 = 1, revision: UInt8 = 3, bodyBytes: Int = 111) -> [UInt8] {
        var body = [UInt8](repeating: 0, count: bodyBytes)
        body[0] = revision
        body[103] = status
        if bodyBytes >= 111 { for i in 0..<4 { body[107 + i] = UInt8(truncatingIfNeeded: seconds >> (8 * UInt32(i))) } }
        return puffinCommandFrame(cmd: 145, seq: 7, payload: [1, result] + body, type: 36)
    }

    func testLockedAndValid() {
        XCTAssertEqual(HistoryLicense.decode(reply(status: 0x40, seconds: 0)),
                       HistoryLicense(state: .locked, secondsLeft: 0, statusBits: 0x40))
        XCTAssertEqual(HistoryLicense.decode(reply(status: 0, seconds: 3_258_429)),
                       HistoryLicense(state: .valid, secondsLeft: 3_258_429))
    }

    func testUndeterminedWinsOverTheLockBit() {
        XCTAssertEqual(HistoryLicense.decode(reply(status: 0xC0, seconds: 5))?.state, .undetermined)
    }

    func testOtherStatusBitsAreNotALock() {
        XCTAssertEqual(HistoryLicense.decode(reply(status: 0x30, seconds: 5))?.state, .valid)
    }

    func testImplausibleTimeIsDropped() {
        let license = HistoryLicense.decode(reply(status: 0, seconds: .max))
        XCTAssertEqual(license?.state, .valid)
        XCTAssertNil(license?.secondsLeft)
    }

    func testRefusal() {
        XCTAssertTrue(HistoryLicense.isRefusal(reply(status: 0, seconds: 0, result: 0, revision: 1, bodyBytes: 107)))
        XCTAssertFalse(HistoryLicense.isRefusal(reply(status: 0, seconds: 0, result: 2)), "PENDING")
        XCTAssertFalse(HistoryLicense.isRefusal(reply(status: 0, seconds: 0)))
        XCTAssertFalse(HistoryLicense.isRefusal([]))
    }

    func testOtherRepliesSayNothing() {
        XCTAssertNil(HistoryLicense.decode(reply(status: 0, seconds: 0, result: 2)), "PENDING placeholder")
        XCTAssertNil(HistoryLicense.decode(reply(status: 0x40, seconds: 0, result: 0)), "refused")
        XCTAssertNil(HistoryLicense.decode(reply(status: 0x40, seconds: 0, revision: 1, bodyBytes: 107)), "revision 1")
        var damaged = reply(status: 0x40, seconds: 0)
        damaged[40] ^= 0xFF
        XCTAssertNil(HistoryLicense.decode(damaged), "damaged")
        XCTAssertNil(HistoryLicense.decode([]))
    }
}

final class PackRelayEventTests: XCTestCase {
    private func frame(event: UInt8, time: UInt32, payload: [UInt8], type: UInt8 = 54) -> [UInt8] {
        let t = (0..<4).map { UInt8(truncatingIfNeeded: time >> (8 * UInt32($0))) }
        return puffinCommandFrame(cmd: event, seq: 1, payload: [0] + t + [0, 0, UInt8(payload.count), 0] + payload, type: type)
    }

    func testNumberTimeAndPayload() {
        let event = PackRelayEvent.decode(frame(event: 2, time: 1_798_596_886, payload: [1, 0x87, 0x02, 0]))
        XCTAssertEqual(event, PackRelayEvent(number: 2, timestamp: 1_798_596_886, payload: [1, 0x87, 0x02, 0]))
    }

    /// Field log 2026-12-30: report 01c50000 one second after event 109 said 19.7 %.
    func testChargeReport() {
        XCTAssertEqual(PackRelayEvent(number: 2, timestamp: 0, payload: [1, 0xC5, 0, 0]).chargePct, 19.7)
        XCTAssertEqual(PackRelayEvent(number: 2, timestamp: 0, payload: [1, 0xE8, 3, 0]).chargePct, 100)
        XCTAssertNil(PackRelayEvent(number: 2, timestamp: 0, payload: [1, 0xE9, 3, 0]).chargePct)
        XCTAssertNil(PackRelayEvent(number: 2, timestamp: 0, payload: [1]).chargePct)
        XCTAssertNil(PackRelayEvent(number: 9, timestamp: 0, payload: [1, 0xC5, 0, 0]).chargePct)
    }

    func testOtherTypesAndDamagedFramesSayNothing() {
        XCTAssertNil(PackRelayEvent.decode(frame(event: 2, time: 1, payload: [1, 2, 3, 4], type: 48)))
        var damaged = frame(event: 2, time: 1, payload: [1, 2, 3, 4])
        damaged[21] ^= 0xFF
        XCTAssertNil(PackRelayEvent.decode(damaged))
        XCTAssertNil(PackRelayEvent.decode([0xAA, 0x01]))
    }
}
