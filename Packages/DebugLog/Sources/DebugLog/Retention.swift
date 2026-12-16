import Foundation

/// One file in the debug-log folder, as the policies see it.
public struct LogFileInfo: Equatable, Sendable {
    public let name: String
    public let sessionId: String
    public let bytes: Int
    public let modified: Date
    public init(name: String, sessionId: String, bytes: Int, modified: Date) {
        self.name = name; self.sessionId = sessionId; self.bytes = bytes; self.modified = modified
    }
}

public enum Retention {
    public static let maxPartBytes = 2 * 1024 * 1024
    public static let maxTotalBytes = 100 * 1024 * 1024
    public static let maxAge: Double = 30 * 24 * 3600
    public static let maxExportBytes = 10 * 1024 * 1024
    public static let maxClipboardBytes = 200 * 1024

    /// Files to delete: anything older than `maxAge`, then the oldest until the total fits `maxTotal`.
    /// The current session is never deleted, even when it alone is over the cap.
    public static func filesToDelete(_ files: [LogFileInfo], currentSession: String, now: Date,
                                     maxTotal: Int = maxTotalBytes, maxAge: Double = maxAge) -> [LogFileInfo] {
        let candidates = files.filter { $0.sessionId != currentSession }
            .sorted { ($0.modified, $0.name) < ($1.modified, $1.name) }
        var doomed: [LogFileInfo] = []
        var total = files.reduce(0) { $0 + $1.bytes }
        for f in candidates {
            let tooOld = now.timeIntervalSince(f.modified) > maxAge
            if tooOld || total > maxTotal {
                doomed.append(f); total -= f.bytes
            }
        }
        return doomed
    }

    /// Which sessions fit an export: the current one whole and first, then older ones newest first
    /// while they fit. `sessions` is (id, bytes, newest modification). Returns included and omitted ids.
    public static func exportPlan(sessions: [(id: String, bytes: Int, modified: Date)], currentSession: String,
                                  cap: Int = maxExportBytes) -> (included: [String], omitted: [String]) {
        let ordered = sessions.sorted { a, b in
            if a.id == currentSession { return true }
            if b.id == currentSession { return false }
            return a.modified > b.modified
        }
        var used = 0, included: [String] = [], omitted: [String] = []
        for s in ordered {
            if s.id == currentSession || used + s.bytes <= cap {
                included.append(s.id); used += s.bytes
            } else {
                omitted.append(s.id)
            }
        }
        return (included, omitted)
    }

    /// The newest lines that fit `cap` bytes (joined with newlines), and how many older lines were cut.
    public static func tail(_ lines: [String], cap: Int) -> (lines: [String], cut: Int) {
        var used = 0, start = lines.count
        while start > 0 {
            let n = lines[start - 1].utf8.count + 1
            if used + n > cap { break }
            used += n; start -= 1
        }
        return (Array(lines[start...]), start)
    }
}
