import Foundation
import WhoopProtocol

/// Persistence for the alarm list and for what the strap holds (`LoadedAlarms`), in an injected
/// `UserDefaults` so tests use a throwaway suite. Pure: no UIKit, no BLE.
struct AlarmBook {
    static let alarmsKey = "noopLite.alarms"
    static let loadedKey = "noopLite.loadedAlarms"
    static let writeStateKey = "noopLite.alarmWriteState"
    static let permissionsAskedKey = "noopLite.alarmPermissionsAsked"
    /// Keys of the single daily alarm this list replaced; read once by the migration, never written again.
    static let legacyEnabledKey = "noopLite.alarmEnabled"
    static let legacyMinutesKey = "noopLite.alarmMinutes"
    static let legacyWeekdaysKey = "noopLite.alarmWeekdays"
    static let migratedLabel = "Alarm"
    /// Wake time the old single alarm used when only its other keys had been written.
    static let legacyDefaultMinutes = 7 * 60

    let defaults: UserDefaults
    let log: (String) -> Void

    /// The saved list. A missing list is migrated from the old single alarm (once), else empty.
    func loadAlarms() -> [StrapAlarm] {
        guard let data = defaults.data(forKey: Self.alarmsKey) else {
            if defaults.object(forKey: Self.alarmsKey) != nil {
                log("Alarm: saved alarm list is not readable data, starting empty")
                return []
            }
            return migrateLegacyAlarm()
        }
        do {
            return try JSONDecoder().decode([StrapAlarm].self, from: data)
        } catch {
            log("Alarm: saved alarm list is corrupt, starting empty: \(error)")
            return []
        }
    }

    func saveAlarms(_ alarms: [StrapAlarm]) {
        guard let data = encode(alarms, what: "alarm list") else { return }
        defaults.set(data, forKey: Self.alarmsKey)
    }

    func loadLoaded() -> LoadedAlarms? {
        guard let data = defaults.data(forKey: Self.loadedKey) else { return nil }
        do {
            return try JSONDecoder().decode(LoadedAlarms.self, from: data)
        } catch {
            log("Alarm: saved strap alarm state is corrupt, treating the strap as unset: \(error)")
            return nil
        }
    }

    func saveLoaded(_ loaded: LoadedAlarms?) {
        guard let loaded else { return defaults.removeObject(forKey: Self.loadedKey) }
        guard let data = encode(loaded, what: "strap alarm state") else { return }
        defaults.set(data, forKey: Self.loadedKey)
    }

    /// Saved so a failed write still shows after a relaunch. Nothing saved (first run, or a build that did not
    /// confirm writes) counts as confirmed, so an update raises no card by itself.
    func loadWriteState() -> AlarmWriteState {
        guard let data = defaults.data(forKey: Self.writeStateKey) else { return .confirmed }
        do {
            return try JSONDecoder().decode(AlarmWriteState.self, from: data)
        } catch {
            log("Alarm: saved write state is corrupt, treating the writes as unconfirmed: \(error)")
            return .failed(reason: "saved state unreadable")
        }
    }

    func saveWriteState(_ state: AlarmWriteState) {
        guard let data = encode(state, what: "alarm write state") else { return }
        defaults.set(data, forKey: Self.writeStateKey)
    }

    /// True once the first alarm was saved and the permission prompts were raised.
    var permissionsAsked: Bool {
        get { defaults.bool(forKey: Self.permissionsAskedKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.permissionsAskedKey) }
    }

    private func encode<T: Encodable>(_ value: T, what: String) -> Data? {
        do {
            return try JSONEncoder().encode(value)
        } catch {
            log("Alarm: could not save the \(what): \(error)")
            return nil
        }
    }

    private func migrateLegacyAlarm() -> [StrapAlarm] {
        let legacyKeys = [Self.legacyEnabledKey, Self.legacyMinutesKey, Self.legacyWeekdaysKey]
        guard legacyKeys.contains(where: { defaults.object(forKey: $0) != nil }) else { return [] }
        let alarm = StrapAlarm(minutes: defaults.object(forKey: Self.legacyMinutesKey) as? Int ?? Self.legacyDefaultMinutes,
                               weekdays: AlarmDays.decode(defaults.object(forKey: Self.legacyWeekdaysKey)),
                               label: Self.migratedLabel,
                               enabled: defaults.bool(forKey: Self.legacyEnabledKey))
        saveAlarms([alarm])
        log("Alarm: migrated the single daily alarm into the alarm list")
        return [alarm]
    }
}
