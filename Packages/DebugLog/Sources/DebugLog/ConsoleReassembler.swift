import Foundation

/// Joins the strap's firmware console text, which arrives cut at arbitrary points across frames, back
/// into whole lines. A line ends at a newline; a fragment left waiting `maxAge` seconds or grown past
/// `maxBytes` is let out anyway and tagged ` [partial]`.
public struct ConsoleReassembler {
    public let maxAge: Double
    public let maxBytes: Int
    private var pending = ""
    private var pendingSince: Double?

    public init(maxAge: Double = 0.5, maxBytes: Int = 512) {
        self.maxAge = maxAge; self.maxBytes = maxBytes
    }

    public var hasPending: Bool { !pending.isEmpty }

    /// Feed one fragment received at `now` (monotonic seconds). Returns the whole lines it completes.
    public mutating func feed(_ fragment: String, now: Double) -> [String] {
        var out = flushIfStale(now: now)
        if pending.isEmpty { pendingSince = now }
        pending += fragment
        while let nl = pending.firstIndex(where: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }) {
            let line = String(pending[..<nl]).trimmingCharacters(in: .whitespaces)
            pending = String(pending[pending.index(after: nl)...])
            if !line.isEmpty { out.append(line) }
            pendingSince = pending.isEmpty ? nil : now
        }
        if pending.trimmingCharacters(in: .whitespaces).isEmpty { pending = ""; pendingSince = nil }
        if pending.utf8.count >= maxBytes { out.append(takePartial()) }
        return out
    }

    /// Let out a fragment that has waited too long.
    public mutating func flushIfStale(now: Double) -> [String] {
        guard let since = pendingSince, !pending.isEmpty, now - since >= maxAge else { return [] }
        return [takePartial()]
    }

    /// Let out whatever is waiting (session end, clear, export).
    public mutating func flushAll() -> [String] {
        pending.isEmpty ? [] : [takePartial()]
    }

    private mutating func takePartial() -> String {
        let line = pending.trimmingCharacters(in: .whitespaces) + " [partial]"
        pending = ""; pendingSince = nil
        return line
    }
}
