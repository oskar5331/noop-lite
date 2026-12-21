import Foundation

/// Settings → Live heart rate. Replaces the "Live HR in background" switch (Oskar, 2026-12-19): a
/// default mode that keeps live HR to certain periods, and a mode that holds it on all the time for
/// the battery test.
enum LiveHrMode: String, CaseIterable {
    /// Default. Live HR only while the app is open or a workout records (Oskar's "yes", 2026-12-19);
    /// the movement nudge window joins this mode later. History still syncs in the background.
    case auto
    /// Live HR held on all the time, also in the background: the battery test's "live all day" run.
    case always

    /// A new key on purpose: the old switch defaulted to on, and everyone starts on the default mode.
    static let defaultsKey = "noopLite.liveHrMode"

    static func load(_ defaults: UserDefaults) -> LiveHrMode {
        defaults.string(forKey: defaultsKey).flatMap(LiveHrMode.init(rawValue:)) ?? .auto
    }

    /// True when the realtime stream (and standard HR) stays on with the app in the background.
    var keepsLiveInBackground: Bool { self == .always }

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .always: return "Always"
        }
    }

    var caption: String {
        switch self {
        case .auto: return "Live while the app is open or a workout records. History still syncs."
        case .always: return "Live all the time, also when the phone is locked. Uses more battery."
        }
    }

    /// Whether live heart rate is wanted right now, for the Battery log and the battery test's live hours.
    func liveHrWanted(appActive: Bool, workoutRecording: Bool) -> Bool {
        keepsLiveInBackground || appActive || workoutRecording
    }
}
