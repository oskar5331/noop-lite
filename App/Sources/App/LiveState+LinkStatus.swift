import Foundation
import WhoopProtocol

extension LiveState {
    /// The one status every screen shows, so no two screens can disagree about the same link.
    var linkStatus: StrapLinkStatus {
        StrapLinkStatus.resolve(bluetoothOff: bluetoothOff, bluetoothNotAllowed: bluetoothNotAllowed,
                                connected: connected, paired: encryptedBond, pairingWindowOver: pairingWindowOver)
    }

    /// Restarts the pairing window on every link change; a new link gets the full window again.
    func restartPairingWindow(seconds: TimeInterval = StrapLinkStatus.pairingWindowSeconds) {
        pairingWindowTask?.cancel()
        pairingWindowTask = nil
        pairingWindowOver = false
        guard connected else { return }
        pairingWindowTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(seconds))
            } catch {
                return   // cancelled: the link changed and a newer window (or none) took over
            }
            self?.pairingWindowOver = true
        }
    }

    /// The connected strap told us what it is: its Bluetooth service first, its own identity a moment later.
    func noteStrapModel(strapId: UUID, family: DeviceFamily, variant: Whoop5Variant, defaults: UserDefaults = .standard) {
        let sameStrap = defaults.string(forKey: StrapModelName.strapIdKey) == strapId.uuidString
        let name = StrapModelName.name(family: family, variant: variant,
                                       remembered: sameStrap ? defaults.string(forKey: StrapModelName.storageKey) : nil)
        defaults.set(strapId.uuidString, forKey: StrapModelName.strapIdKey)
        defaults.set(name, forKey: StrapModelName.storageKey)
        if strapModelName != name { strapModelName = name }
    }
}
