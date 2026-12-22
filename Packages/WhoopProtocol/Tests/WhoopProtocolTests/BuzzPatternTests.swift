import XCTest
@testable import WhoopProtocol

final class BuzzPatternTests: XCTestCase {
    private let all = BuzzPattern.suggested + BuzzPattern.variations

    /// The 8 waveform bytes and the overall loop byte of the 12-byte body `customBuzz` writes.
    private func wire(_ pattern: BuzzPattern) -> [UInt8] {
        let body = MaverickHaptics.customBuzz(steps: pattern.steps, plays: pattern.plays)
        XCTAssertEqual(body.count, 12, pattern.name)
        return Array(body[1..<9]) + [body[11]]
    }

    func testOneSuggestedPatternPerMessageInOrder() {
        XCTAssertEqual(BuzzPattern.suggested.map(\.message), BuzzPattern.Message.allCases)
        XCTAssertTrue(BuzzPattern.suggested.allSatisfy { $0.variation.isEmpty })
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
    }

    func testSuggestedBytes() {
        let expected: [[UInt8]] = [
            [47, 0, 0, 0, 0, 0, 0, 0, 0],
            [47, 47, 47, 152, 47, 0, 0, 0, 0],
            [47, 47, 47, 152, 47, 152, 47, 0, 0],
            [1, 138, 1, 0, 0, 0, 0, 0, 0],
            [47, 47, 47, 152, 47, 47, 47, 0, 0],
            [47, 152, 47, 192, 47, 152, 47, 0, 0],
            [129, 47, 142, 47, 142, 47, 142, 0, 1]
        ]
        XCTAssertEqual(BuzzPattern.suggested.map(wire), expected)
    }

    func testVariationBytes() {
        let expected: [[UInt8]] = [
            [129, 47, 136, 47, 136, 47, 136, 0, 1],
            [129, 47, 148, 47, 148, 47, 148, 0, 1],
            [129, 14, 142, 14, 142, 14, 142, 0, 1],
            [12, 138, 12, 138, 1, 0, 0, 0, 0],
            [47, 142, 47, 0, 0, 0, 0, 0, 0]
        ]
        XCTAssertEqual(BuzzPattern.variations.map(wire), expected)
    }

    func testLongestPlayCountsEveryBuzzPauseAndRepeat() {
        XCTAssertEqual(BuzzPattern.suggested[0].longestPlaySeconds, 1.26, accuracy: 0.001)
        // Error: (10 ms lead-in + 3 buzzes + 3 pauses of 140 ms) x 2 + margin
        XCTAssertEqual(BuzzPattern.suggested[6].longestPlaySeconds, 5.92, accuracy: 0.001)
    }

    /// Nothing is cut or changed by the encoder's caps, so what the page describes is what is sent.
    func testEveryPatternFitsTheCaps() {
        for pattern in all {
            let played = MaverickHaptics.playedSteps(pattern.steps, plays: pattern.plays)
            XCTAssertLessThanOrEqual(played.count, HapticStepEncoder.slotCount, pattern.name)
            XCTAssertEqual(HapticStepEncoder.bytes(for: played).filter { $0 != HapticStepEncoder.emptyByte }.count,
                           played.count, pattern.name)
            XCTAssertTrue(Set(HapticStepEncoder.bytes(for: played)).isSubset(of: HapticStepEncoder.allowedBytes))
            XCTAssertEqual(MaverickHaptics.clampedPlays(pattern.plays), pattern.plays, pattern.name)
        }
    }
}
