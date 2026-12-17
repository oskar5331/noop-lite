import Foundation

/// Joins the strap's firmware console text, which arrives cut at arbitrary points across frames, back
/// into whole lines. A line ends at a newline; a fragment left waiting `maxAge` seconds or grown past
/// `maxBytes` is let out anyway and tagged ` [partial]`. Each line carries the `tag` (the strap's own
/// batch time) of the fragment its first character came in, since console text reaches the phone in
/// bursts long after the strap wrote it.
public struct ConsoleReassembler {
    public let maxAge: Double
    public let maxBytes: Int
    private var pending = ""
    private var pendingSince: Double?
    private var pendingTag: String?

    public init(maxAge: Double = 3, maxBytes: Int = 512) {
        self.maxAge = maxAge; self.maxBytes = maxBytes
    }

    public var hasPending: Bool { !pending.isEmpty }

    /// Feed one fragment received at `now` (monotonic seconds). Returns the whole lines it completes.
    public mutating func feed(_ fragment: String, now: Double) -> [String] {
        feedTagged(fragment, now: now, tag: nil).map(\.line)
    }

    /// As `feed`, with each line's tag (the tag of the fragment the line started in).
    public mutating func feedTagged(_ fragment: String, now: Double, tag: String?) -> [(line: String, tag: String?)] {
        var out = flushIfStaleTagged(now: now)
        if pending.isEmpty { pendingSince = now; pendingTag = tag }
        pending += fragment
        while let nl = pending.firstIndex(where: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }) {
            let line = String(pending[..<nl]).trimmingCharacters(in: .whitespaces)
            pending = String(pending[pending.index(after: nl)...])
            if !line.isEmpty { out.append((line, pendingTag)) }
            pendingSince = pending.isEmpty ? nil : now
            pendingTag = tag
        }
        if pending.trimmingCharacters(in: .whitespaces).isEmpty { pending = ""; pendingSince = nil }
        if pending.utf8.count >= maxBytes { out.append(takePartial()) }
        return out
    }

    /// Let out a fragment that has waited too long.
    public mutating func flushIfStale(now: Double) -> [String] { flushIfStaleTagged(now: now).map(\.line) }

    public mutating func flushIfStaleTagged(now: Double) -> [(line: String, tag: String?)] {
        guard let since = pendingSince, !pending.isEmpty, now - since >= maxAge else { return [] }
        return [takePartial()]
    }

    /// Let out whatever is waiting (session end, clear, export).
    public mutating func flushAll() -> [String] { flushAllTagged().map(\.line) }

    public mutating func flushAllTagged() -> [(line: String, tag: String?)] {
        pending.isEmpty ? [] : [takePartial()]
    }

    private mutating func takePartial() -> (line: String, tag: String?) {
        let line = pending.trimmingCharacters(in: .whitespaces) + " [partial]"
        let tag = pendingTag
        pending = ""; pendingSince = nil; pendingTag = nil
        return (line, tag)
    }
}
