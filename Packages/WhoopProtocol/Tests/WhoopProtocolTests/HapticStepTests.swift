import XCTest
@testable import WhoopProtocol

final class HapticStepTests: XCTestCase {
    private func bytes(_ steps: [HapticStep]) -> [UInt8] { HapticStepEncoder.bytes(for: steps) }

    func testEffectsAreAllowedFromOneThrough123ExceptTheLongBuzz() {
        XCTAssertEqual(bytes([.effect(1)]).first, 1)
        XCTAssertEqual(bytes([.effect(123)]).first, 123)
        XCTAssertEqual(bytes([.effect(47)]), [47, 0, 0, 0, 0, 0, 0, 0])
        for rejected: UInt8 in [0, 118, 124, 128, 152, 251, 255] {
            XCTAssertEqual(bytes([.effect(rejected)]), [UInt8](repeating: 0, count: 8), "effect \(rejected)")
        }
    }

    func testPausesRoundToTenMsAndClamp() {
        XCTAssertEqual(bytes([.pause(ms: 240)]).first, 152)
        XCTAssertEqual(bytes([.pause(ms: 244)]).first, 152)
        XCTAssertEqual(bytes([.pause(ms: 245)]).first, 153)
        XCTAssertEqual(bytes([.pause(ms: 10)]).first, 129)
        XCTAssertEqual(bytes([.pause(ms: 0)]).first, 129)
        XCTAssertEqual(bytes([.pause(ms: -50)]).first, 129)
        XCTAssertEqual(bytes([.pause(ms: 1230)]).first, 251)
        XCTAssertEqual(bytes([.pause(ms: 5000)]).first, 251)
        XCTAssertEqual(bytes([.pause(ms: Int.max)]).first, 251)
    }

    func testMoreThanEightStepsAreTruncatedAndShortRowsPadded() {
        XCTAssertEqual(bytes([Int](1...10).map { .effect(UInt8($0)) }), [1, 2, 3, 4, 5, 6, 7, 8])
        XCTAssertEqual(bytes([.effect(47), .pause(ms: 240), .effect(14)]), [47, 152, 14, 0, 0, 0, 0, 0])
        XCTAssertEqual(bytes([]), [UInt8](repeating: 0, count: 8))
    }

    func testSkippedEffectsDoNotLeaveGaps() {
        XCTAssertEqual(bytes([.effect(118), .effect(47)]), [47, 0, 0, 0, 0, 0, 0, 0])
    }

    func testEncodedBytesAreAlwaysAllowed() {
        let steps: [HapticStep] = [.effect(255), .pause(ms: 99_999), .effect(118), .effect(123), .pause(ms: 1)]
        XCTAssertTrue(Set(bytes(steps)).isSubset(of: HapticStepEncoder.allowedBytes))
        XCTAssertFalse(HapticStepEncoder.allowedBytes.contains(118))
        for byte: UInt8 in 124...128 { XCTAssertFalse(HapticStepEncoder.allowedBytes.contains(byte), "\(byte)") }
        for byte: UInt8 in 252...255 { XCTAssertFalse(HapticStepEncoder.allowedBytes.contains(byte), "\(byte)") }
        XCTAssertEqual(HapticStepEncoder.allowedBytes.count, 1 + 122 + 123)
    }

    func testCustomBuzzBody() {
        XCTAssertEqual(MaverickHaptics.customBuzz(steps: [.effect(47), .pause(ms: 240), .effect(47)]),
                       [0x01, 47, 152, 47, 0, 0, 0, 0, 0, 0x00, 0x00, 0x00])
        XCTAssertEqual(MaverickHaptics.customBuzz(steps: [.effect(47)]).count, 12)
    }

    func testCustomBuzzPlaysMapToOverallLoopAndClamp() {
        let cases: [(plays: Int, loop: UInt8)] = [(1, 0), (5, 4), (0, 0), (-3, 0), (6, 4), (100, 4)]
        for item in cases {
            let body = MaverickHaptics.customBuzz(steps: [.effect(47)], plays: item.plays)
            XCTAssertEqual(body.count, 12)
            XCTAssertEqual(body.last, item.loop, "plays \(item.plays)")
        }
    }

    func testRepeatingRowsGetTheLoopGapAndLeadIn() {
        let row: [HapticStep] = [.effect(1), .pause(ms: 300), .effect(1), .pause(ms: 300), .effect(1), .effect(47)]
        XCTAssertEqual(Array(MaverickHaptics.customBuzz(steps: row, plays: 3)[1...8]), [129, 1, 158, 1, 158, 1, 47, 158])
        XCTAssertEqual(Array(MaverickHaptics.customBuzz(steps: row, plays: 1)[1...8]), [1, 158, 1, 158, 1, 47, 0, 0])
        XCTAssertEqual(AlarmHapticPattern.custom(steps: row, loops: true).effects, [129, 1, 158, 1, 158, 1, 47, 158])
        XCTAssertEqual(AlarmHapticPattern.custom(steps: row, loops: false).effects, [1, 158, 1, 158, 1, 47, 0, 0])
        // Already starts and ends with a pause: unchanged.
        XCTAssertEqual(HapticStepEncoder.loopSafe([.pause(ms: 50), .effect(47), .pause(ms: 100)]),
                       [.pause(ms: 50), .effect(47), .pause(ms: 100)])
        // No free slot: written as is.
        let full = [HapticStep](repeating: .effect(47), count: HapticStepEncoder.slotCount)
        XCTAssertEqual(HapticStepEncoder.loopSafe(full), full)
        XCTAssertEqual(HapticStepEncoder.loopSafe([]), [])
        // One free slot: the gap wins over the lead-in.
        let seven = [HapticStep](repeating: .effect(1), count: 7)
        XCTAssertEqual(HapticStepEncoder.loopSafe(seven), seven + [.pause(ms: 300)])
        // An effect the encoder drops doesn't count: the row really starts with the pause.
        XCTAssertEqual(HapticStepEncoder.loopSafe([.effect(118), .pause(ms: 300), .effect(1)]),
                       [.pause(ms: 300), .effect(1), .pause(ms: 300)])
        XCTAssertEqual(HapticStepEncoder.loopSafe([.effect(118)]), [])
    }

    func testLoopingCustomAlarmUsesProvenRepeatsAndDuration() {
        let looped = AlarmHapticPattern.custom(steps: [.effect(47)], loops: true)
        XCTAssertEqual(looped.repeats, 7)
        let body = AlarmPayload.setAlarmRev4(wakeEpochMs: 1_700_000_000_000, alarmId: 6, pattern: looped)
        XCTAssertEqual(body[18], 7)
        XCTAssertEqual(body[19], 30)
        XCTAssertEqual(AlarmHapticPattern.custom(steps: [.effect(47)], loops: false).repeats, 0)
    }

    func testCustomAlarmPatternHasNoRepeatsOrCrescendo() {
        let pattern = AlarmHapticPattern.custom(steps: [.effect(14), .pause(ms: 300), .effect(14)])
        XCTAssertEqual(pattern.effects, [14, 158, 14, 0, 0, 0, 0, 0])
        XCTAssertEqual(pattern.repeats, 0)
        XCTAssertFalse(pattern.crescendo)
        let body = AlarmPayload.setAlarmRev4(wakeEpochMs: 1_700_000_000_000, alarmId: 6, pattern: pattern)
        XCTAssertEqual(Array(body[8..<20]), [14, 158, 14, 0, 0, 0, 0, 0, 0, 0, 0, 30])
        XCTAssertEqual(body.count, 20)
    }

    func testDescription() {
        XCTAssertEqual(HapticStepEncoder.describe([.effect(47), .pause(ms: 240), .effect(14)]),
                       "47, pause 240 ms, 14")
        XCTAssertEqual(HapticStepEncoder.describe([]), "(empty)")
    }

    func testDescriptionShowsWhatIsSentNotWhatWasEntered() {
        // 118 is skipped and 245 ms rounds to 250 ms on the wire; the log must say the same.
        XCTAssertEqual(HapticStepEncoder.describe([.effect(118), .effect(47), .pause(ms: 245)]),
                       "47, pause 250 ms")
        XCTAssertTrue(HapticStepEncoder.isEmpty([.effect(118)]))
        XCTAssertFalse(HapticStepEncoder.isEmpty([.pause(ms: 240)]))
    }

    func testShortBuzzIsTheCanonicalEffectWithoutItsTrailingPause() {
        XCTAssertEqual(MaverickHaptics.customBuzz(steps: MaverickHaptics.shortBuzzSteps),
                       [0x01, 47, 0, 0, 0, 0, 0, 0, 0, 0x00, 0x00, 0x00])
        XCTAssertEqual(Array(MaverickHaptics.notificationBuzz(loops: 1)[1...2]), [47, 152], "full buzz keeps the pause")
    }
}
