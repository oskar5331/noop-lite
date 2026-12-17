import XCTest
@testable import NoopLite

final class RestCueScheduleTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_765_969_200)

    /// Cues (as "remaining x pulses") a 1 s ticker sees over a countdown of `seconds`.
    private func cuesWithOneSecondTicks(rest seconds: Int) -> [String] {
        var timer = RestTimer()
        timer.start(at: t0, seconds: seconds)
        var out: [String] = []
        for tick in 0...(seconds + 3) {
            if let cue = timer.nextCue(now: t0.addingTimeInterval(TimeInterval(tick))) {
                out.append("\(cue.remainingSeconds)x\(cue.pulses)")
            }
        }
        return out
    }

    func testExactCueSequenceWithOneSecondTicks() {
        XCTAssertEqual(cuesWithOneSecondTicks(rest: 60), ["10x1", "5x1", "3x1", "2x1", "1x3"])
    }

    func testShortRestSkipsCuesAtOrAboveItsLength() {
        XCTAssertEqual(cuesWithOneSecondTicks(rest: 10), ["5x1", "3x1", "2x1", "1x3"])
        XCTAssertEqual(cuesWithOneSecondTicks(rest: 3), ["2x1", "1x3"])
    }

    func testLateTicksFireOnlyTheMostUrgentDueCue() {
        var timer = RestTimer()
        timer.start(at: t0, seconds: 60)
        XCTAssertNil(timer.nextCue(now: t0.addingTimeInterval(49)), "11 s left: nothing due")
        // 2.5 s left: 10, 5 and 3 are all due; only the 3 s cue buzzes, the others are spent.
        XCTAssertEqual(timer.nextCue(now: t0.addingTimeInterval(57.5)), RestCueSchedule.Cue(remainingSeconds: 3, pulses: 1))
        XCTAssertNil(timer.nextCue(now: t0.addingTimeInterval(57.6)))
        XCTAssertEqual(timer.nextCue(now: t0.addingTimeInterval(58)), RestCueSchedule.Cue(remainingSeconds: 2, pulses: 1))
        // The next tick lands just after the end (inside the late grace): the last cue still fires, once.
        XCTAssertEqual(timer.nextCue(now: t0.addingTimeInterval(61)), RestCueSchedule.Cue(remainingSeconds: 1, pulses: 3))
        XCTAssertNil(timer.nextCue(now: t0.addingTimeInterval(61.5)))
    }

    func testAVeryLateTickFiresNothing() {
        var timer = RestTimer()
        timer.start(at: t0, seconds: 60)
        XCTAssertNil(timer.nextCue(now: t0.addingTimeInterval(500)))
        XCTAssertNil(timer.nextCue(now: t0.addingTimeInterval(501)))
    }

    func testATickJustPastTheEndStillFiresTheFinalCue() {
        var timer = RestTimer()
        timer.start(at: t0, seconds: 60)
        XCTAssertEqual(timer.nextCue(now: t0.addingTimeInterval(61.5)), RestCueSchedule.Cue(remainingSeconds: 1, pulses: 3))
        XCTAssertNil(timer.nextCue(now: t0.addingTimeInterval(62)))
    }

    func testANewMarkRestartsTheSchedule() {
        var timer = RestTimer()
        timer.start(at: t0, seconds: 30)
        XCTAssertNotNil(timer.nextCue(now: t0.addingTimeInterval(25)))   // 5 s cue
        timer.start(at: t0.addingTimeInterval(26), seconds: 30)
        XCTAssertNil(timer.nextCue(now: t0.addingTimeInterval(27)))
        XCTAssertEqual(timer.nextCue(now: t0.addingTimeInterval(26 + 21))?.remainingSeconds, 10)
        timer.stop()
        XCTAssertNil(timer.nextCue(now: t0.addingTimeInterval(200)))
    }

    func testPulseCountsRespectTheStrapBuzzCap() {
        for cue in RestCueSchedule.cues {
            XCTAssertLessThanOrEqual(cue.pulses, StrapProbe.maxBuzzLoops)
            XCTAssertGreaterThanOrEqual(cue.pulses, 1)
        }
        XCTAssertEqual(RestCueSchedule.cues.map(\.remainingSeconds), [10, 5, 3, 2, 1])
    }

    func testScheduleSurvivesAResumeAndOldSnapshotsStillDecode() throws {
        var timer = RestTimer()
        timer.start(at: t0, seconds: 60)
        XCTAssertNotNil(timer.nextCue(now: t0.addingTimeInterval(52)))   // 10 s cue fired
        let decoded = try JSONDecoder().decode(RestTimer.self, from: JSONEncoder().encode(timer))
        XCTAssertEqual(decoded, timer)
        var resumed = decoded
        XCTAssertNil(resumed.nextCue(now: t0.addingTimeInterval(53)), "10 s cue is not repeated after a restart")

        // A snapshot written before `cueSchedule` existed.
        let old = Data(#"{"startedAt":0,"seconds":90,"dueConsumed":false}"#.utf8)
        let legacy = try JSONDecoder().decode(RestTimer.self, from: old)
        XCTAssertEqual(legacy.seconds, 90)
        XCTAssertEqual(legacy.cueSchedule, RestCueSchedule())
        XCTAssertEqual(try JSONDecoder().decode(RestTimer.self, from: Data("{}".utf8)), RestTimer())
    }
}
