import XCTest
@testable import WhoopProtocol

final class AlarmPatternTests: XCTestCase {
    // 1_700_000_000_123 ms -> secs 00 f1 53 65, subsec be 0f
    private let epochMs: Int64 = 1_700_000_000_123
    private let head: [UInt8] = [0x04, 0x01, 0x00, 0xf1, 0x53, 0x65, 0xbe, 0x0f]

    private func body(id: UInt8 = 1, _ p: AlarmHapticPattern) -> [UInt8] {
        AlarmPayload.setAlarmRev4(wakeEpochMs: epochMs, alarmId: id, pattern: p)
    }

    func testStandardIsByteIdenticalToTheLegacyBody() {
        let legacy = AlarmPayload.setAlarmRev4(wakeEpochMs: epochMs)
        XCTAssertEqual(legacy, body(.standard))
        XCTAssertEqual(legacy.count, 20)
        XCTAssertEqual(legacy, head + [47, 152, 0, 0, 0, 0, 0, 0, 0, 0, 7, 30])
    }

    func testPresetBytes() {
        XCTAssertEqual(body(.standardCrescendo), head + [47, 152, 0, 0, 0, 0, 0, 0, 0, 0, 7, 30, 1])
        XCTAssertEqual(body(.tripleBuzz), head + [47, 47, 47, 0, 0, 0, 0, 0, 0, 0, 2, 30])
        XCTAssertEqual(body(.effect152), head + [152, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 30])
    }

    func testCrescendoOnlyAddsATrailingByte() {
        XCTAssertEqual(body(.standardCrescendo).count, 21)
        XCTAssertEqual(Array(body(.standardCrescendo).dropLast()), body(.standard))
    }

    func testAlarmIdIsClampedToOneThroughSix() {
        XCTAssertEqual(AlarmPayload.alarmIdRange, 1...6)
        XCTAssertEqual(body(id: 0, .standard)[1], 1)
        XCTAssertEqual(body(id: 7, .standard)[1], 6)
        XCTAssertEqual(body(id: 255, .standard)[1], 6)
        for id in UInt8(1)...6 { XCTAssertEqual(body(id: id, .standard)[1], id) }
    }

    func testEffectsOutsideTheAllowlistBecomeZero() {
        XCTAssertEqual(AlarmPayload.alarmEffectAllowlist, HapticStepEncoder.allowedBytes)
        let p = AlarmHapticPattern(name: "x", effects: [47, 118, 124, 128, 252, 255, 152, 251], repeats: 1)
        XCTAssertEqual(Array(body(p)[8..<16]), [47, 0, 0, 0, 0, 0, 152, 251])
    }

    func testShortAndLongEffectListsAreNormalisedToEight() {
        let short = AlarmHapticPattern(name: "s", effects: [47], repeats: 1)
        XCTAssertEqual(Array(body(short)[8..<16]), [47, 0, 0, 0, 0, 0, 0, 0])
        let long = AlarmHapticPattern(name: "l", effects: [UInt8](repeating: 47, count: 12), repeats: 1)
        XCTAssertEqual(body(long).count, 20)
        XCTAssertEqual(Array(body(long)[8..<16]), [UInt8](repeating: 47, count: 8))
    }

    func testRepeatsAreClampedToSeven() {
        XCTAssertEqual(AlarmPayload.alarmMaxRepeats, 7)
        XCTAssertEqual(body(AlarmHapticPattern(name: "r", effects: [47], repeats: 8))[18], 7)
        XCTAssertEqual(body(AlarmHapticPattern(name: "r", effects: [47], repeats: 255))[18], 7)
        XCTAssertEqual(body(AlarmHapticPattern(name: "r", effects: [47], repeats: 0))[18], 0)
    }

    func testDurationIsAlwaysThirtySeconds() {
        XCTAssertEqual(AlarmPayload.alarmDurationSeconds, 30)
        for p in [AlarmHapticPattern.standard, .standardCrescendo, .tripleBuzz, .effect152] {
            XCTAssertEqual(body(p)[19], 30)
        }
    }

    func testCrescendoByteIsZeroOrOne() {
        XCTAssertFalse(body(.standard).count > 20)
        XCTAssertEqual(body(.standardCrescendo)[20], 1)
    }
}
