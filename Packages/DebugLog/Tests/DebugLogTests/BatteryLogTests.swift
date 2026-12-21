import XCTest
@testable import DebugLog

final class BatteryLogTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_797_600_000)

    private func reading(phone: Int?, strap: Double?, mv: Int?, live: Bool, charging: Bool = false) -> BatteryReading {
        BatteryReading(phonePct: phone, phoneCharging: charging, strapPct: strap, strapMv: mv, liveHr: live)
    }

    func testBatteryLineCarriesBothBatteriesLiveStateAndMode() {
        let line = BatteryLog.line(reading(phone: 83, strap: 72, mv: 3912, live: true), mode: "always")
        XCTAssertEqual(line, "Battery: phone=83% strap=72% 3912mV liveHR=on mode=always")
    }

    func testBatteryLineMarksChargingAndUnknowns() {
        let line = BatteryLog.line(reading(phone: 40, strap: nil, mv: nil, live: false, charging: true), mode: "auto")
        XCTAssertEqual(line, "Battery: phone=40% charging strap=-- --mV liveHR=off mode=auto")
        XCTAssertEqual(BatteryLog.line(reading(phone: nil, strap: 50, mv: 3800, live: false), mode: "auto"),
                       "Battery: phone=-- strap=50% 3800mV liveHR=off mode=auto")
    }

    func testSummaryGivesHoursDropsPerHourAndLiveHours() {
        var run = BatteryTestRun(now: t0, start: reading(phone: 100, strap: 90, mv: 4100, live: true), mode: "auto")
        run.sample(reading(phone: 90, strap: 85, mv: 4000, live: false), now: t0.addingTimeInterval(6 * 3600))
        let endAt = t0.addingTimeInterval(24 * 3600)
        let end = reading(phone: 76, strap: 78, mv: 3900, live: false)
        run.sample(end, now: endAt)
        XCTAssertEqual(run.summary(end: end, now: endAt, mode: "auto"),
                       "BATTERY TEST END: hours=24.0 strapDropPerHour=0.50% phoneDropPerHour=1.00% liveHrHours=6.0"
                       + " | strap 90%→78% 4100mV→3900mV, phone 100%→76%, mode=auto")
    }

    func testLiveTimeCountsOnlyIntervalsThatStartedLive() {
        var run = BatteryTestRun(now: t0, start: reading(phone: 100, strap: 90, mv: nil, live: false), mode: "auto")
        run.sample(reading(phone: 99, strap: 90, mv: nil, live: true), now: t0.addingTimeInterval(3600))
        run.sample(reading(phone: 98, strap: 89, mv: nil, live: true), now: t0.addingTimeInterval(3 * 3600))
        run.sample(reading(phone: 97, strap: 89, mv: nil, live: false), now: t0.addingTimeInterval(4 * 3600))
        XCTAssertEqual(run.liveSeconds, 3 * 3600, accuracy: 0.001)
    }

    func testClockSteppingBackAddsNoLiveTime() {
        var run = BatteryTestRun(now: t0, start: reading(phone: 100, strap: 90, mv: nil, live: true), mode: "auto")
        run.sample(reading(phone: 100, strap: 90, mv: nil, live: true), now: t0.addingTimeInterval(-600))
        XCTAssertEqual(run.liveSeconds, 0)
        run.sample(reading(phone: 100, strap: 90, mv: nil, live: true), now: t0.addingTimeInterval(1800))
        XCTAssertEqual(run.liveSeconds, 1800, accuracy: 0.001)
    }

    func testShortRunOrUnknownEndGivesNoRate() {
        XCTAssertNil(BatteryTestRun.dropPerHour(from: 90, to: 89, hours: BatteryTestRun.minRateHours / 2))
        XCTAssertNil(BatteryTestRun.dropPerHour(from: 90, to: nil, hours: 10))
        XCTAssertEqual(BatteryTestRun.dropPerHour(from: 90, to: 80, hours: 10), 1)
    }

    func testModeSwitchedMidRunShowsBothModes() {
        let run = BatteryTestRun(now: t0, start: reading(phone: 100, strap: 90, mv: nil, live: false), mode: "auto")
        let end = reading(phone: 90, strap: 88, mv: nil, live: true)
        XCTAssertTrue(run.summary(end: end, now: t0.addingTimeInterval(3600), mode: "always").hasSuffix("mode=auto→always"))
    }

    func testPhoneChargedDuringRunIsFlagged() {
        var run = BatteryTestRun(now: t0, start: reading(phone: 80, strap: 90, mv: nil, live: false), mode: "auto")
        run.sample(reading(phone: 95, strap: 89, mv: nil, live: false, charging: true), now: t0.addingTimeInterval(3600))
        let end = reading(phone: 90, strap: 88, mv: nil, live: false)
        run.sample(end, now: t0.addingTimeInterval(7200))
        XCTAssertTrue(run.summary(end: end, now: t0.addingTimeInterval(7200), mode: "auto")
            .contains("(phone was charged during the test)"))
    }

    func testRunSurvivesARelaunchThroughCodable() throws {
        var run = BatteryTestRun(now: t0, start: reading(phone: 100, strap: 90, mv: 4100, live: true), mode: "auto")
        run.sample(reading(phone: 99, strap: 90, mv: 4090, live: true), now: t0.addingTimeInterval(900))
        let decoded = try JSONDecoder().decode(BatteryTestRun.self, from: JSONEncoder().encode(run))
        XCTAssertEqual(decoded, run)
    }
}
