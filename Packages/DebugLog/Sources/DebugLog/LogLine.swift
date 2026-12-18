import Foundation

/// Which part of the system a debug-log line comes from. Written as the third field of every line.
public enum LogChannel: String, CaseIterable, Sendable {
    case app = "APP"
    case bleTx = "BLE-TX"
    case bleRx = "BLE-RX"
    case firmware = "FW-CONSOLE"
    case state = "STATE"
    case user = "USER"
}

/// How much the on-disk log keeps. Normal shortens long hex payloads; Verbose keeps every byte.
public enum LogLevel: String, Sendable {
    case normal, verbose
}

public enum LogLine {
    /// The format version written in every session header. Bump when the line layout changes.
    public static let formatVersion = 1

    /// Split an in-app log line into its channel and its text. App lines arrive as `[HH:mm:ss] text`
    /// (or bare `text`); the old second-resolution stamp is dropped because the file line carries its own.
    public static func classify(_ raw: String) -> (LogChannel, String) {
        let text = stripLegacyStamp(raw)
        if text.hasPrefix("strap: ") { return (.firmware, String(text.dropFirst(7))) }
        if text.hasPrefix("strap@"), let end = text.range(of: ": ") {
            // strap@<unix seconds>: text — keep the strap's own time in front for the writer to read.
            return (.firmware, String(text[text.index(text.startIndex, offsetBy: 6)..<end.lowerBound]) + "|" + text[end.upperBound...])
        }
        if text.hasPrefix("USER ") { return (.user, String(text.dropFirst(5))) }
        if text.hasPrefix("STATE ") { return (.state, String(text.dropFirst(6))) }
        if text.hasPrefix("Probe: DOUBLE_TAP") { return (.state, "strap event " + text.dropFirst(7)) }
        if text.hasPrefix("Probe: ") { return (.user, "PROBE " + text.dropFirst(7)) }
        if text.hasPrefix("→ ") || text.hasPrefix("-> ") { return (.bleTx, text) }
        let lower = text.lowercased()
        if lower.hasPrefix("command response") || lower.contains("raw frame")
            || lower.hasPrefix("frame rejected") || lower.hasPrefix("hr notify")
            || lower.hasPrefix("reboot: strap acked") || lower.hasPrefix("clock: ") {
            return (.bleRx, text)
        }
        for key in stateKeywords where lower.contains(key) { return (.state, text) }
        return (.app, text)
    }

    /// Split `<unix>|text` (from a `strap@<unix>: text` line) into the strap time and the text.
    public static func splitStrapTime(_ s: String) -> (Double?, String) {
        guard let bar = s.firstIndex(of: "|"), let t = Double(s[..<bar]) else { return (nil, s) }
        return (t, String(s[s.index(after: bar)...]))
    }

    /// `HH:mm:ss.SSS` local, for the strap's own time on firmware lines.
    public static func shortStamp(_ date: Date, timeZone: TimeZone) -> String {
        String(isoStamp(date, timeZone: timeZone).dropFirst(11).prefix(12))
    }

    static let stateKeywords = [
        "connected", "disconnect", "connecting", "bond", "pairing", "scan", "wrist_on", "wrist_off",
        "battery", "charging", "sync ", "sync:", "backfill", "reconnect", "powered", "bluetooth",
    ]

    static func stripLegacyStamp(_ s: String) -> String {
        // "[12:34:56] " is 11 characters.
        guard s.count >= 11, s.hasPrefix("["), let close = s.firstIndex(of: "]"),
              s.distance(from: s.startIndex, to: close) == 9 else { return s }
        let inner = s[s.index(after: s.startIndex)..<close]
        guard inner.allSatisfy({ $0.isNumber || $0 == ":" }) else { return s }
        var rest = s[s.index(after: close)...]
        if rest.first == " " { rest = rest.dropFirst() }
        return String(rest)
    }

    /// One file line: `<local ISO-8601 with ms and offset> +<seconds since session start> <CHANNEL> <text>`.
    public static func format(wall: Date, timeZone: TimeZone, monotonic: Double,
                              channel: LogChannel, text: String) -> String {
        "\(isoStamp(wall, timeZone: timeZone)) +\(String(format: "%.3f", max(0, monotonic))) "
            + "\(channel.rawValue) \(escape(text))"
    }

    /// A saved line shortened for a glance (the floating Mark panel): `HH:mm:ss text`, without the date,
    /// the zone, the seconds-since-launch and the channel. A line in another shape comes back unchanged.
    public static func glance(_ line: String) -> String {
        let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: false)
        let timeStartChars = 11, timeEndChars = 19   // "2026-12-18T13:52:04.123+02:00" -> "13:52:04"
        guard parts.count == 4, parts[0].count > timeEndChars, parts[1].hasPrefix("+"),
              LogChannel(rawValue: String(parts[2])) != nil else { return line }
        let stamp = parts[0]
        let time = stamp[stamp.index(stamp.startIndex, offsetBy: timeStartChars)..<stamp.index(stamp.startIndex, offsetBy: timeEndChars)]
        return "\(time) \(parts[3])"
    }

    /// Keep one event on one line.
    public static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\r", with: "\\r").replacingOccurrences(of: "\n", with: "\\n")
    }

    public static func isoStamp(_ date: Date, timeZone: TimeZone) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        // Round to whole milliseconds first so 0.123 s doesn't print as .122 from binary rounding.
        let totalMs = (date.timeIntervalSince1970 * 1000).rounded()
        let ms = Int(totalMs.truncatingRemainder(dividingBy: 1000) + 1000) % 1000
        let whole = Date(timeIntervalSince1970: ((totalMs - Double(ms)) / 1000))
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: whole)
        let off = timeZone.secondsFromGMT(for: whole)
        let sign = off < 0 ? "-" : "+"
        let a = abs(off)
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d.%03d%@%02d:%02d",
                      c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0,
                      ms, sign, a / 3600, (a % 3600) / 60)
    }

    /// Normal level: a hex run of 16+ characters becomes `<N bytes hex>` so frames stay readable and small.
    public static func compactHex(_ s: String) -> String {
        // swiftlint:disable:next unexplained_try_optional - reason: constant pattern; if it ever failed the line is written unshortened
        guard let re = try? NSRegularExpression(pattern: "\\b[0-9a-fA-F]{16,}\\b") else { return s }
        let ns = s as NSString
        var out = s
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)).reversed() {
            let n = m.range.length / 2
            out = (out as NSString).replacingCharacters(in: m.range, with: "<\(n) bytes hex>")
        }
        return out
    }
}
