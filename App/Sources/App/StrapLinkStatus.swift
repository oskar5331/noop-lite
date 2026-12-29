import Foundation

/// What the user can do with the strap right now, in the words every screen shows (top line, Settings, Strap test).
/// "Connected" is reserved for a paired link: a link without pairing only gives heart rate and battery
/// (Oskar, 2026-12-29: "Connected, not paired" read as not connected and was cut off).
enum StrapLinkStatus: CaseIterable, Equatable {
    case connected, connecting, hrOnly, notConnected, bluetoothOff, bluetoothNotAllowed

    /// The handshake is normally answered within half a second; a link still unpaired after this is HR only.
    static let pairingWindowSeconds: TimeInterval = 5

    /// How the status dot reads; the view maps it to a theme colour.
    enum Tone: Equatable { case good, limited, idle, problem }

    /// `paired` is the genuine encrypted bond, never the live-HR shortcut (`LiveState.bonded`).
    static func resolve(bluetoothOff: Bool, bluetoothNotAllowed: Bool, connected: Bool, paired: Bool,
                        pairingWindowOver: Bool) -> StrapLinkStatus {
        if bluetoothNotAllowed { return .bluetoothNotAllowed }
        if bluetoothOff { return .bluetoothOff }
        guard connected else { return .notConnected }
        if paired { return .connected }
        return pairingWindowOver ? .hrOnly : .connecting
    }

    var text: String {
        switch self {
        case .connected: return "Connected"
        case .connecting: return "Connecting"
        case .hrOnly: return "HR only"
        case .notConnected: return "Not connected"
        case .bluetoothOff: return "Bluetooth is off"
        case .bluetoothNotAllowed: return "Bluetooth not allowed"
        }
    }

    var tone: Tone {
        switch self {
        case .connected: return .good
        case .hrOnly: return .limited
        case .connecting, .notConnected: return .idle
        case .bluetoothOff, .bluetoothNotAllowed: return .problem
        }
    }

    /// Without a settled link the last battery reading is old, so the top line leaves it out.
    var showsBattery: Bool { self == .connected || self == .hrOnly }
}
