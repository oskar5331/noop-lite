import XCTest
import WhoopProtocol
@testable import NoopLite

final class WorkoutFactsTests: XCTestCase {
    private func samples(_ times: [Int]) -> [HRSample] { times.map { HRSample(ts: $0, bpm: 120) } }

    func test_no_gaps() {
        let facts = WorkoutFacts.compute(samples([100, 101, 102, 103]))
        XCTAssertEqual(facts, WorkoutFacts(sampleCount: 4, maxGapSeconds: 1, gapsOverThreshold: 0))
        XCTAssertEqual(facts.logLine, "Workout: 4 HR samples, max gap 1 s, gaps over 5 s: 0")
    }

    func test_gap_of_exactly_threshold_is_not_over() {
        let facts = WorkoutFacts.compute(samples([100, 105]))
        XCTAssertEqual(facts.maxGapSeconds, 5)
        XCTAssertEqual(facts.gapsOverThreshold, 0)
    }

    func test_counts_gaps_over_threshold_and_ignores_input_order() {
        let facts = WorkoutFacts.compute(samples([120, 100, 101, 107, 108]))
        XCTAssertEqual(facts.maxGapSeconds, 12)
        XCTAssertEqual(facts.gapsOverThreshold, 2)
    }

    func test_empty_and_single_sample() {
        XCTAssertEqual(WorkoutFacts.compute([]), WorkoutFacts(sampleCount: 0, maxGapSeconds: 0, gapsOverThreshold: 0))
        XCTAssertEqual(WorkoutFacts.compute(samples([5])).maxGapSeconds, 0)
    }
}
