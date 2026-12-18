import Foundation

/// Bluetooth turned off while a strap was linked. iOS reports `.poweredOff` but sends no
/// `didDisconnectPeripheral` for the link it just lost, so without this the app kept showing a green
/// "Connected" (Oskar's report, 2026-12-18). The link is then ended through the normal disconnect path.
enum RadioOffLink {
    /// True when the radio went off with a link the app still counts as up.
    static func mustEndLink(radioOff: Bool, connected: Bool, peripheralKnown: Bool) -> Bool {
        radioOff && connected && peripheralKnown
    }
}
