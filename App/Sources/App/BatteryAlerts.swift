import Foundation

/// Posts "Strap charged" and "Strap battery low" from the strap's battery readings, using upstream's
/// `BatteryAlertPolicy` (fires once per crossing; the persisted flags survive relaunches, so a reading
/// that wobbles across a line can't repeat it). Each alert has its own Settings switch.
@MainActor
final class BatteryAlerts {
    static let fullIdentifier = "noopLite.battery.full"
    static let lowIdentifier = "noopLite.battery.low"
    static let lowAlertedKey = "noopLite.battery.lowAlerted"
    static let fullAlertedKey = "noopLite.battery.fullAlerted"

    private let center: ReminderCenter
    private let defaults: UserDefaults
    private let settings: () -> (full: Bool, low: Bool)
    private let log: (String) -> Void

    init(center: ReminderCenter, defaults: UserDefaults, settings: @escaping () -> (full: Bool, low: Bool),
         log: @escaping (String) -> Void) {
        self.center = center
        self.defaults = defaults
        self.settings = settings
        self.log = log
    }

    /// A new strap battery reading. `now` is when it arrived.
    func update(pct: Int, charging: Bool?, now: Date) {
        let r = BatteryAlertPolicy.evaluate(pct: pct, charging: charging,
                                            lowAlerted: defaults.bool(forKey: Self.lowAlertedKey),
                                            fullAlerted: defaults.bool(forKey: Self.fullAlertedKey))
        // The flags advance even when a switch is off, so turning it on later can't fire a stale crossing.
        defaults.set(r.newLowAlerted, forKey: Self.lowAlertedKey)
        defaults.set(r.newFullAlerted, forKey: Self.fullAlertedKey)
        let (fullOn, lowOn) = settings()
        if r.clearFull {
            center.remove(identifier: Self.fullIdentifier)
            center.removeDelivered(identifier: Self.fullIdentifier)
        }
        if r.fireFull && fullOn {
            center.add(identifier: Self.fullIdentifier, title: "Strap charged",
                       body: "\(pct)%. You can take it off the charger.", at: now)
            log("Battery alert: strap charged (\(pct)%)")
        }
        if r.fireLow && lowOn {
            center.add(identifier: Self.lowIdentifier, title: "Strap battery low",
                       body: "\(pct)% left. Charge it before tonight.", at: now)
            log("Battery alert: strap low (\(pct)%)")
        }
    }
}
