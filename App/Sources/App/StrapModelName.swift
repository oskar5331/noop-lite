import Foundation
import WhoopProtocol

/// The model name on Settings → Strap: the strap the app last connected to, kept across launches.
enum StrapModelName {
    static let storageKey = "lastStrapModelName"
    /// Which strap the stored name belongs to, so a second strap never inherits it.
    static let strapIdKey = "lastStrapModelStrapId"
    static let whoop4 = "WHOOP 4.0"
    static let whoop5 = "WHOOP 5.0"
    static let whoopMG = "WHOOP MG"
    /// A 5.0 and an MG use the same Bluetooth service, so until the strap identifies itself it can be either.
    static let whoop5OrMG = "WHOOP 5.0 / MG"
    /// Shown before the first connection: 5.0 is the strap this app is made for.
    static let fallback = whoop5

    /// `variant` is read from the strap a moment after connecting; until then the
    /// 5.0 or MG `remembered` for this same strap stands.
    static func name(family: DeviceFamily, variant: Whoop5Variant, remembered: String?) -> String {
        guard family == .whoop5 else { return whoop4 }
        switch variant {
        case .mg: return whoopMG
        case .fiveZero: return whoop5
        case .unknown:
            guard let remembered, remembered == whoop5 || remembered == whoopMG else { return whoop5OrMG }
            return remembered
        }
    }
}
