import XCTest
@testable import NoopLite

@MainActor
final class BatteryAlertsTests: XCTestCase {
    private final class FakeCenter: ReminderCenter {
        var added: [String] = []
        var removedDelivered: [String] = []
        func add(identifier: String, title: String, body: String, at date: Date) { added.append(identifier) }
        func remove(identifier: String) {}
        func removeDelivered(identifier: String) { removedDelivered.append(identifier) }
        func requestAuthorization(completion: @escaping (Bool, Error?) -> Void) {}
    }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeDefaults() -> UserDefaults {
        let name = "BatteryAlertsTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name) ?? .standard
    }

    func testChargedFiresOnceAndIsClearedBelowFull() {
        let center = FakeCenter()
        let alerts = BatteryAlerts(center: center, defaults: makeDefaults(), settings: { (true, true) }, log: { _ in })
        alerts.update(pct: 100, charging: true, now: now)
        alerts.update(pct: 100, charging: true, now: now)
        XCTAssertEqual(center.added, [BatteryAlerts.fullIdentifier])
        alerts.update(pct: 99, charging: false, now: now)
        XCTAssertEqual(center.removedDelivered, [BatteryAlerts.fullIdentifier])
    }

    func testLowFiresOnceAndNotWhileCharging() {
        let center = FakeCenter()
        let alerts = BatteryAlerts(center: center, defaults: makeDefaults(), settings: { (true, true) }, log: { _ in })
        alerts.update(pct: 15, charging: true, now: now)
        XCTAssertTrue(center.added.isEmpty)
        alerts.update(pct: 15, charging: false, now: now)
        alerts.update(pct: 14, charging: false, now: now)
        XCTAssertEqual(center.added, [BatteryAlerts.lowIdentifier])
    }

    func testSwitchesOffPostNothing() {
        let center = FakeCenter()
        let alerts = BatteryAlerts(center: center, defaults: makeDefaults(), settings: { (false, false) }, log: { _ in })
        alerts.update(pct: 100, charging: true, now: now)
        alerts.update(pct: 10, charging: false, now: now)
        XCTAssertTrue(center.added.isEmpty)
    }
}
