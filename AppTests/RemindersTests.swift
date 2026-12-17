import XCTest
@testable import NoopLite

final class RemindersTests: XCTestCase {
    private final class FakeCenter: ReminderCenter {
        var pending: [String: (body: String, at: Date)] = [:]
        var addCount = 0
        func add(identifier: String, title: String, body: String, at date: Date) {
            XCTAssertEqual(title, "Open noop-lite")
            pending[identifier] = (body, date)
            addCount += 1
        }
        func remove(identifier: String) { pending[identifier] = nil }
        func requestAuthorization(completion: @escaping (Bool, Error?) -> Void) { completion(true, nil) }
    }

    private let now = Date(timeIntervalSince1970: 1_700_000_000)
    private let id = Reminders.identifier(for: .alarmsCoverage)

    private func make() -> (Reminders, FakeCenter) {
        let name = "RemindersTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        guard let defaults = UserDefaults(suiteName: name) else { preconditionFailure("no defaults suite") }
        let center = FakeCenter()
        return (Reminders(center: center, defaults: defaults, log: { _ in }), center)
    }

    func testIdentifierAndBodyText() {
        XCTAssertEqual(id, "noopLite.reminder.alarmsCoverage")
        XCTAssertEqual(Reminders.bodyText(detail: nil), "Your strap needs to sync.")
        XCTAssertEqual(Reminders.bodyText(detail: "Alarms after 07:00 Mon aren't on the strap"),
                       "Your strap needs to sync.\nAlarms after 07:00 Mon aren't on the strap")
    }

    func testOnePendingPerKindAndLatestWins() {
        let (reminders, center) = make()
        reminders.schedule(kind: .alarmsCoverage, at: now.addingTimeInterval(100), detail: "a", key: now, now: now)
        reminders.schedule(kind: .alarmsCoverage, at: now.addingTimeInterval(200), detail: "b", key: now, now: now)
        XCTAssertEqual(center.pending.count, 1)
        XCTAssertEqual(center.pending[id]?.at, now.addingTimeInterval(200))
        XCTAssertTrue(center.pending[id]?.body.hasSuffix("b") ?? false)
    }

    func testSameReminderIsNotAddedAgainBeforeOrAfterItFired() {
        let (reminders, center) = make()
        reminders.schedule(kind: .alarmsCoverage, at: now.addingTimeInterval(100), detail: "a", key: now, now: now)
        reminders.schedule(kind: .alarmsCoverage, at: now.addingTimeInterval(100), detail: "a", key: now, now: now)
        reminders.schedule(kind: .alarmsCoverage, at: now.addingTimeInterval(150), detail: "a", key: now,
                           now: now.addingTimeInterval(120))
        XCTAssertEqual(center.addCount, 1)
    }

    func testCancelRemovesAndAllowsTheSameTextAgain() {
        let (reminders, center) = make()
        reminders.schedule(kind: .alarmsCoverage, at: now.addingTimeInterval(100), detail: "a", key: now, now: now)
        reminders.cancel(kind: .alarmsCoverage)
        XCTAssertTrue(center.pending.isEmpty)
        reminders.schedule(kind: .alarmsCoverage, at: now.addingTimeInterval(100), detail: "a", key: now, now: now)
        XCTAssertEqual(center.addCount, 2)
    }

    func testSameTextWithALaterKeyIsANewReminder() {
        let (reminders, center) = make()
        let week: TimeInterval = 7 * 86_400
        reminders.schedule(kind: .alarmsCoverage, at: now.addingTimeInterval(100), detail: "a", key: now, now: now)
        reminders.schedule(kind: .alarmsCoverage, at: now.addingTimeInterval(week + 100), detail: "a",
                           key: now.addingTimeInterval(week), now: now.addingTimeInterval(week))
        XCTAssertEqual(center.addCount, 2)
    }
}
