import Foundation

/// Whether the strap hands out its stored history, as it reports itself in the revision 3 GET_HELLO (145)
/// reply. A WHOOP 5.0 on recent firmware counts a certificate down; once it locks, history requests are
/// accepted but nothing is sent, which looks exactly like an empty sync that never ends.
///
/// Layout: docs/protocol/PROTOCOL_TRANSPORT.md, "Hello - command 145". What the bits and the trailing word
/// mean is reported by other clients, not published by WHOOP, so anything unexpected decodes as nil.
public struct HistoryLicense: Equatable, Codable, Sendable {
    public enum State: String, Equatable, Codable, Sendable {
        case valid, locked
        /// The strap has not worked out its lock state yet; the lock bit means nothing then.
        case undetermined
    }

    public let state: State
    /// Time left on the certificate; nil when the strap's number is not plausible.
    public let secondsLeft: Int?
    /// The raw status bits, for the debug log.
    public let statusBits: UInt32

    public init(state: State, secondsLeft: Int?, statusBits: UInt32 = 0) {
        self.state = state; self.secondsLeft = secondsLeft; self.statusBits = statusBits
    }

    /// GET_HELLO body asking for the revision that carries the lock state. Read-only.
    public static let request: [UInt8] = [revision]

    private static let revision: UInt8 = 3
    private static let helloCommand: UInt8 = 145
    private static let successResult: UInt8 = 1
    /// FAILURE and UNSUPPORTED.
    private static let refusedResults: Set<UInt8> = [0, 3]
    private static let responseTypes: Set<UInt8> = [36, UInt8(PuffinPacketType.puffinCommandResponse)]
    private static let lockedBit: UInt32 = 0x40
    private static let undeterminedBit: UInt32 = 0x80
    /// The reported certificate lasts 45 days; anything past a year is a moved field, not a countdown.
    private static let maxPlausibleSeconds = 366 * 86_400

    private static let typeOffset = 8, commandOffset = 10, resultOffset = 12, bodyOffset = 13
    private static let statusBodyOffset = 103, secondsBodyOffset = 107, bodyBytes = 111
    private static let crcBytes = 4

    /// nil for every other frame, a damaged one, the all-zero PENDING placeholder the strap sends first, and
    /// the refusal of firmware that does not know revision 3.
    public static func decode(_ frame: [UInt8]) -> HistoryLicense? {
        guard frame.count >= bodyOffset + bodyBytes + crcBytes,
              responseTypes.contains(frame[typeOffset]), frame[commandOffset] == helloCommand,
              frame[resultOffset] == successResult, frame[bodyOffset] == revision,
              verifyFrame(frame, family: .whoop5).ok else { return nil }
        let bits = u32(frame, bodyOffset + statusBodyOffset)
        let seconds = Int(u32(frame, bodyOffset + secondsBodyOffset))
        let state: State = bits & undeterminedBit != 0 ? .undetermined : (bits & lockedBit != 0 ? .locked : .valid)
        return HistoryLicense(state: state, secondsLeft: seconds <= maxPlausibleSeconds ? seconds : nil, statusBits: bits)
    }

    /// The strap answered, but its firmware does not know revision 3.
    public static func isRefusal(_ frame: [UInt8]) -> Bool {
        frame.count > resultOffset + crcBytes && responseTypes.contains(frame[typeOffset])
            && frame[commandOffset] == helloCommand && refusedResults.contains(frame[resultOffset])
            && verifyFrame(frame, family: .whoop5).ok
    }

    private static func u32(_ f: [UInt8], _ i: Int) -> UInt32 {
        UInt32(f[i]) | UInt32(f[i + 1]) << 8 | UInt32(f[i + 2]) << 16 | UInt32(f[i + 3]) << 24
    }
}
