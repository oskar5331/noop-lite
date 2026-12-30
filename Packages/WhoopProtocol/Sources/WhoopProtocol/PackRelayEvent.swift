import Foundation

/// An event of the battery pack itself, relayed by the strap as packet type 54 while a pack is attached. Its
/// event numbers are the pack's own, not the strap's `EventNumber`.
///
/// Seen on a WHOOP 5.0 on firmware 50.43.2.0 every 10 to 15 seconds while charging (2026-12-30 log).
public struct PackRelayEvent: Equatable, Sendable {
    public let number: Int
    /// Unix seconds.
    public let timestamp: Int
    public let payload: [UInt8]

    /// The pack's charge report. The other known event carries the pack's serial number and Bluetooth address,
    /// so only this one's payload may be logged.
    public static let chargeReport = 2

    /// The pack's charge in percent, from a charge report. Checked on a real strap (2026-12-30): the report said
    /// 19.7 one second after event 109 did.
    public var chargePct: Double? {
        guard number == Self.chargeReport, payload.count >= 3 else { return nil }
        let tenths = Int(payload[1]) | Int(payload[2]) << 8
        return tenths <= Self.fullTenths ? Double(tenths) / 10 : nil
    }

    private static let fullTenths = 1000
    private static let packetType: UInt8 = 54
    private static let typeOffset = 8, numberOffset = 10, timeOffset = 12, payloadOffset = 20
    private static let crcBytes = 4

    public static func decode(_ frame: [UInt8]) -> PackRelayEvent? {
        guard frame.count >= payloadOffset + crcBytes, frame[typeOffset] == packetType,
              verifyFrame(frame, family: .whoop5).ok else { return nil }
        let time = (0..<4).reduce(0) { $0 | Int(frame[timeOffset + $1]) << (8 * $1) }
        return PackRelayEvent(number: Int(frame[numberOffset]), timestamp: time,
                              payload: Array(frame[payloadOffset..<(frame.count - crcBytes)]))
    }
}
