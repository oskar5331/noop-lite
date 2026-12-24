import XCTest
import WhoopProtocol
@testable import NoopLite

final class AlarmBookTests: XCTestCase {
    private var suites: [String] = []

    private func makeBook() -> (AlarmBook, UserDefaults, () -> [String]) {
        let name = "AlarmBookTests.\(UUID().uuidString)"
        suites.append(name)
        guard let defaults = UserDefaults(suiteName: name) else { preconditionFailure("no defaults suite") }
        var lines: [String] = []
        let book = AlarmBook(defaults: defaults, log: { lines.append($0) })
        return (book, defaults, { lines })
    }

    override func tearDown() {
        for name in suites { UserDefaults().removePersistentDomain(forName: name) }
        super.tearDown()
    }

    func testFreshInstallIsEmpty() {
        let (book, _, _) = makeBook()
        XCTAssertEqual(book.loadAlarms(), [])
        XCTAssertNil(book.loadLoaded())
    }

    func testAFailedWriteSurvivesARelaunch() {
        let (book, _, _) = makeBook()
        XCTAssertEqual(book.loadWriteState(), .confirmed)
        book.saveWriteState(.failed(reason: "lost"))
        XCTAssertEqual(book.loadWriteState(), .failed(reason: "lost"))
    }

    func testMigratesTheOldDailyAlarm() {
        let (book, defaults, lines) = makeBook()
        defaults.set(true, forKey: AlarmBook.legacyEnabledKey)
        defaults.set(6 * 60 + 45, forKey: AlarmBook.legacyMinutesKey)
        defaults.set([2, 3, 4, 5, 6], forKey: AlarmBook.legacyWeekdaysKey)
        let alarms = book.loadAlarms()
        XCTAssertEqual(alarms.count, 1)
        XCTAssertEqual(alarms[0].minutes, 405)
        XCTAssertEqual(alarms[0].weekdays, [2, 3, 4, 5, 6])
        XCTAssertTrue(alarms[0].enabled)
        XCTAssertEqual(alarms[0].label, "Alarm")
        XCTAssertFalse(lines().isEmpty)
        // Saved, so a second launch reads the list and does not migrate again.
        defaults.set(false, forKey: AlarmBook.legacyEnabledKey)
        XCTAssertEqual(book.loadAlarms(), alarms)
    }

    func testMigrationKeepsEveryDayAndDisabledState() {
        let (book, defaults, _) = makeBook()
        defaults.set(false, forKey: AlarmBook.legacyEnabledKey)
        let alarms = book.loadAlarms()
        XCTAssertEqual(alarms.first?.weekdays, AlarmDays.all)
        XCTAssertEqual(alarms.first?.minutes, AlarmBook.legacyDefaultMinutes)
        XCTAssertEqual(alarms.first?.enabled, false)
    }

    func testRoundTrip() {
        let (book, _, _) = makeBook()
        let alarm = StrapAlarm(minutes: 90, weekdays: [1, 7], label: "Gym", enabled: true,
                               skippedOccurrence: Date(timeIntervalSince1970: 1_700_000_000.25), crescendo: true)
        book.saveAlarms([alarm])
        XCTAssertEqual(book.loadAlarms(), [alarm])
        let slot = PlannedSlot(slotId: 2, occurrence: AlarmOccurrence(fireAt: Date(timeIntervalSince1970: 1_700_003_600),
                                                                      alarmIds: [alarm.id], crescendo: true))
        let loaded = LoadedAlarms(slots: [slot], writtenAt: Date(timeIntervalSince1970: 1_700_000_000))
        book.saveLoaded(loaded)
        XCTAssertEqual(book.loadLoaded(), loaded)
        book.saveLoaded(nil)
        XCTAssertNil(book.loadLoaded())
    }

    func testCorruptJsonFallsBackToEmptyAndLogs() {
        let (book, defaults, lines) = makeBook()
        defaults.set(Data("not json".utf8), forKey: AlarmBook.alarmsKey)
        defaults.set(Data("{".utf8), forKey: AlarmBook.loadedKey)
        XCTAssertEqual(book.loadAlarms(), [])
        XCTAssertNil(book.loadLoaded())
        XCTAssertEqual(lines().count, 2)
    }
}
