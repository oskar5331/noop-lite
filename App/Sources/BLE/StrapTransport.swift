import Foundation

/// The seam between the strap session logic (framing, frame routing, command send, history backfill)
/// and the radio. noop-lite addition; upstream BLEManager talks to CoreBluetooth directly.
///
/// Production never sets one: `BLEManager.send()` writes to the connected peripheral's command
/// characteristic and `peripheral(_:didUpdateValueFor:error:)` feeds notifications in. A test attaches a
/// transport with `BLEManager.attachTransportForTesting(_:model:)`, after which:
///   - outbound: every frame `send()` builds goes to `writeCommand(_:withResponse:)` instead;
///   - inbound: the transport answers by calling `BLEManager.ingestNotification(_:from:peripheralId:)`,
///     which is the exact body the CoreBluetooth delegate runs.
/// The connect / bond / reconnect / watchdog machinery is untouched and is not exercised by this seam.
@MainActor
protocol StrapTransport: AnyObject {
    func writeCommand(_ frame: [UInt8], withResponse: Bool)
}
