import Foundation
import DebugLog

/// Strap test → Debug actions. Everything here writes only the debug log folder (see `DebugLogger`),
/// except the optional confirm buzz, which sends one x1 buzz (the probe's existing, capped command).
@MainActor
extension AppModel {
    static let debugTestPresets = ["Pairing", "Reconnect / out of range", "Alarm wake", "Buzz", "Double-tap",
                                   "Overnight sync (sleep)", "Wear on/off", "Charging", "Reboot", "Other"]

    var debugLogger: DebugLogger? { live.debugLogger }

    /// When on, the strap gives one short buzz to confirm that a mark, test step or alarm change from the
    /// phone reached it. Off by default, so it doesn't add buzzes to a buzz or alarm test.
    var confirmBuzz: Bool {
        get { UserDefaults.standard.bool(forKey: DebugLogger.confirmBuzzKey) }
        set {
            objectWillChange.send()
            UserDefaults.standard.set(newValue, forKey: DebugLogger.confirmBuzzKey)
            debugLogger?.record(.state, "confirm-buzz \(newValue ? "on" : "off")")
        }
    }

    /// Writes `MARK #N` and returns it, so the note sheet can link its note to N (nil without a log folder).
    @discardableResult
    func debugMark() -> DebugLogger.MarkStamp? {
        let stamp = debugLogger?.mark()
        if let stamp { floatingMark.lastMarkNumber = stamp.number }
        confirmToStrap("mark")
        return stamp
    }

    /// The optional note after a Mark, logged as `NOTE #N (+15 s): text`.
    func debugNote(_ text: String, for mark: DebugLogger.MarkStamp) { debugLogger?.note(text, for: mark) }

    /// Debug log › Options › Floating Mark button; the change is logged like the other options.
    func setFloatingMark(_ on: Bool) {
        objectWillChange.send()
        floatingMark.enabled = on
        if on { floatingMark.hiddenThisLaunch = false }
        debugLogger?.record(.state, "floating-mark \(on ? "on" : "off")")
    }

    /// "Hide until next launch" in the floating Mark panel.
    func hideFloatingMarkThisLaunch() {
        floatingMark.hiddenThisLaunch = true
        debugLogger?.record(.state, "floating-mark hidden until next launch")
    }

    func debugStartTest(_ name: String) {
        debugLogger?.startTest(name)
        confirmToStrap("test start")
    }

    func debugEndTest(result: String) {
        debugLogger?.endTest(result: result)
        confirmToStrap("test end")
    }

    /// One x1 buzz after an update from the phone, if the switch is on and the link is ready.
    func confirmToStrap(_ what: String) {
        guard confirmBuzz, live.connected, live.encryptedBond else { return }
        debugLogger?.record(.user, "PROBE confirm buzz x1 (\(what))")
        ble.buzzStrap(loops: 1)
    }

    /// Current link, bond, battery, wear and sync state, one line each, for snapshots and export summaries.
    func debugSnapshotLines() -> [String] {
        let f = ISO8601DateFormatter()
        let synced = live.lastSyncedAt.map { f.string(from: Date(timeIntervalSince1970: $0)) } ?? "never"
        return [
            "state: connected=\(live.connected) bonded=\(live.bonded) encrypted=\(live.encryptedBond) "
                + "worn=\(live.worn) battery=\(live.batteryPct.map { String(Int($0)) + "%" } ?? "?")",
            "sync: last=\(synced) error=\(live.lastSyncError ?? "none")",
            "settings: alarms=\(alarms.filter(\.enabled).count)/\(alarms.count) on, strap holds \(loadedAlarms?.slots.count ?? 0) "
                + "experiments=\(experimentsEnabled) verbose=\(debugLogger?.verbose ?? false) confirmBuzz=\(confirmBuzz) "
                + "floatingMark=\(floatingMark.enabled)",
        ]
    }

    func strapInfoLine(_ logger: DebugLogger) -> String {
        "strap-info model=\(selectedModel.rawValue) id=\(logger.hashedId(ble.deviceId)) "
            + "bonded=\(live.bonded) encrypted=\(live.encryptedBond)"
    }

    /// Read-only database counts for the export: rows per table, newest HR sample. No health values.
    func debugStoreLines() async -> [String] {
        guard let store = repo.store else { return ["store: not open"] }
        var out: [String] = []
        // swiftlint:disable:next unexplained_try_optional - reason: store stats are optional extras in the export summary; absent means unreadable
        if let counts = try? await store.storageRowCounts() {
            out.append("store rows: " + counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
                .joined(separator: " "))
        }
        // swiftlint:disable:next unexplained_try_optional - reason: as above, an unreadable newest-sample time is simply left out
        if let ts = try? await store.latestHRSampleTs(deviceId: ble.deviceId) {
            out.append("store newest HR sample: \(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(ts))))")
        }
        // swiftlint:disable:next unexplained_try_optional - reason: as above, an unreadable cursor is simply left out
        if let trim = try? await store.cursor("strap_trim") { out.append("cursor strap_trim=\(trim)") }
        return out.isEmpty ? ["store: no stats"] : out
    }

    /// Snapshot, flush and build the share file (used by Share and by Capture bug report).
    func debugExport(bugReport: String? = nil) async -> URL? {
        guard let logger = debugLogger else {
            do { return try exportLogFile() } catch {
                live.append(log: Self.stamped("Debug log export failed: \(error)"))
                return nil
            }
        }
        if let bugReport {
            logger.record(.user, "BUG-REPORT")
            for l in debugSnapshotLines() { logger.record(.state, "snapshot " + l) }
            logger.note(bugReport)
        }
        let summary = debugSnapshotLines() + (await debugStoreLines())
        do { return try logger.exportFile(summary: summary) } catch {
            logger.record(.state, "export failed: \(error)")
            return nil
        }
    }
}
