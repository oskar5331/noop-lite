import Foundation

/// Recently used workout activities for the picker, most recent first.
/// Logic copied from upstream `RecentSportsPrefs` (see UPSTREAM.md), with a noop-lite key and the
/// `UserDefaults` passed in rather than defaulted.
enum WorkoutRecents {
    static let key = "noopLite.workout.recents"

    /// Short enough to sit above the full catalogue without scrolling.
    static let maxCount = 5

    static func encode(_ names: [String]) -> String { names.joined(separator: ",") }

    static func decode(_ raw: String) -> [String] {
        raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Front-inserts `name`, dedupes case-insensitively and caps at `maxCount`. A blank name or one
    /// containing a comma is ignored: it cannot ride the comma-joined encoding.
    static func recording(_ name: String, into current: [String]) -> [String] {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.contains(",") else { return current }
        var list = current.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        list.insert(trimmed, at: 0)
        return Array(list.prefix(maxCount))
    }

    static func recent(_ defaults: UserDefaults) -> [String] {
        decode(defaults.string(forKey: key) ?? "")
    }

    /// Call on Start, not on taps in the picker, so an abandoned sheet leaves the list untouched.
    static func recordSelection(_ name: String, in defaults: UserDefaults) {
        defaults.set(encode(recording(name, into: recent(defaults))), forKey: key)
    }
}
