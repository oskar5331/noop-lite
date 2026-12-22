import XCTest
import WhoopProtocol
@testable import NoopLite

final class BuzzBlindTestTests: XCTestCase {
    private func makeTest() -> BuzzBlindTest { BuzzBlindTest(shuffle: { $0 }) }

    func testPlaysEverySuggestedPatternTwice() {
        let test = BuzzBlindTest()
        XCTAssertEqual(test.rounds.count, BuzzPattern.suggested.count * BuzzBlindTest.repeatsPerPattern)
        for pattern in BuzzPattern.suggested {
            XCTAssertEqual(test.rounds.filter { $0 == pattern }.count, BuzzBlindTest.repeatsPerPattern, pattern.name)
        }
    }

    func testWaitCoversTheLongestPattern() {
        let wait = BuzzBlindTest().playGuardSeconds
        for pattern in BuzzPattern.suggested { XCTAssertGreaterThanOrEqual(wait, pattern.longestPlaySeconds, pattern.name) }
    }

    func testUsesTheInjectedOrder() {
        let test = BuzzBlindTest(shuffle: { $0.reversed() })
        XCTAssertEqual(test.current?.message, BuzzPattern.suggested.last?.message)
    }

    func testAnswersAdvanceAndTheTestEnds() {
        var test = makeTest()
        XCTAssertEqual(test.roundNumber, 1)
        while let current = test.current { XCTAssertEqual(test.answer(current.message)?.isRight, true) }
        XCTAssertTrue(test.isFinished)
        XCTAssertEqual(test.rightCount, test.rounds.count)
        XCTAssertEqual(test.roundNumber, test.rounds.count)
        XCTAssertNil(test.answer(.error))
        XCTAssertEqual(test.answers.count, test.rounds.count)
        XCTAssertEqual(test.summaryLogLine, "blind test 14 of 14 right")
    }

    func testScoresNameWhatAPatternWasMistakenFor() {
        var test = makeTest()
        test.answer(.simple)          // round 1 is Simple buzz
        test.answer(.pleaseConfirm)   // round 2 is Check phone
        XCTAssertEqual(test.scores, [
            BuzzBlindTest.Score(message: .simple, right: 1, total: 1, feltAs: []),
            BuzzBlindTest.Score(message: .checkPhone, right: 0, total: 1, feltAs: [.pleaseConfirm])
        ])
        XCTAssertEqual(test.summaryLogLine, "blind test 1 of 2 right; Check phone 0/1 (felt as Please confirm)")
    }
}
