import XCTest
@testable import NoopLite

@MainActor
final class DoubleTapTestTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_765_969_200)

    private func defaults() -> UserDefaults { UserDefaults(suiteName: UUID().uuidString) ?? .standard }

    func testSwitchIsPersisted() {
        let d = defaults()
        let test = DoubleTapTest(defaults: d)
        XCTAssertFalse(test.isOn)
        test.isOn = true
        XCTAssertTrue(DoubleTapTest(defaults: d).isOn)
    }

    func testRecordNumbersTapsAndLogsProbeLines() throws {
        let test = DoubleTapTest(defaults: defaults())
        XCTAssertEqual(test.record(strapTs: 1_765_969_200, receivedAt: t0.addingTimeInterval(1.5)), 1)
        let second = test.record(strapTs: 1_765_969_210, receivedAt: t0.addingTimeInterval(11.5))
        XCTAssertEqual(second, 2)
        test.noteNotified(number: second, at: t0.addingTimeInterval(12))
        XCTAssertEqual(test.tapLogLine(number: 2),
                       "Probe: Double-tap test #2: strap 1765969210, received +1.5 s, notified +2.0 s")
        XCTAssertEqual(test.summaryLogLine, "Probe: Double-tap test: 2 taps, median 1.5 s, worst 1.5 s")
    }

    func testNotificationFailureLeavesNotifiedEmpty() {
        let test = DoubleTapTest(defaults: defaults())
        let n = test.record(strapTs: 1_765_969_200, receivedAt: t0)
        test.noteNotified(number: n, at: nil)
        XCTAssertTrue(test.tapLogLine(number: n)?.hasSuffix("notified n/a") ?? false)
    }

    func testResetForgetsTheTapsAndRestartsNumbering() {
        let test = DoubleTapTest(defaults: defaults())
        _ = test.record(strapTs: 1_765_969_200, receivedAt: t0)
        _ = test.record(strapTs: 1_765_969_210, receivedAt: t0.addingTimeInterval(10))
        test.reset()
        XCTAssertEqual(test.summary.count, 0)
        XCTAssertNil(test.tapLogLine(number: 1))
        XCTAssertEqual(test.record(strapTs: 1_765_969_220, receivedAt: t0.addingTimeInterval(20)), 1)
    }
}
