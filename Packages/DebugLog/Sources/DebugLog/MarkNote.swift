import Foundation

/// The note that follows a Mark. Mark writes `MARK #N` at tap time; the optional note typed afterwards is
/// logged as `NOTE #N (+15 s): text`, so a reader can join the two by N and see how long after the moment
/// it was written (Oskar's ask, 2026-12-18: one number links the timestamp and the message).
public enum MarkNote {
    /// Longest note kept; the same cap the unlinked note always had, so one note can't flood the log.
    public static let maxChars = 500

    /// The linked note line, or nil when the text is empty after trimming (Skip, or only spaces).
    /// A clock that steps back between mark and note gives `+0 s`, never a negative offset.
    public static func line(number: Int, markedAt: Date, now: Date, text: String) -> String? {
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxChars))
        guard !trimmed.isEmpty else { return nil }
        let offsetSeconds = max(0, Int(now.timeIntervalSince(markedAt)))
        return "NOTE #\(number) (+\(offsetSeconds) s): \(trimmed)"
    }
}
