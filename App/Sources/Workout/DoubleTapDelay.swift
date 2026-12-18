import Foundation

/// One double-tap seen during the Strap test. `strapTs` is the strap's own event time (unix s).
struct DoubleTapRecord: Equatable {
    var strapTs: Int?
    var receivedAt: Date
    var notifiedAt: Date?

    /// Seconds from the strap event to the phone receiving it; nil without a strap timestamp.
    var delaySeconds: Double? {
        strapTs.map { receivedAt.timeIntervalSince1970 - Double($0) }
    }

    var notifiedDelaySeconds: Double? {
        guard let strapTs, let notifiedAt else { return nil }
        return notifiedAt.timeIntervalSince1970 - Double(strapTs)
    }
}

/// Running summary of the Strap test's "Double-tap test". Pure: no clock reads.
struct DoubleTapDelaySummary: Equatable {
    private(set) var records: [DoubleTapRecord] = []

    mutating func add(_ record: DoubleTapRecord) { records.append(record) }

    var count: Int { records.count }

    /// Stamps when the local notification was posted for tap `number` (1-based). A number outside the
    /// list (the test was reset meanwhile) is ignored.
    mutating func noteNotified(number: Int, at date: Date) {
        guard records.indices.contains(number - 1) else { return }
        records[number - 1].notifiedAt = date
    }

    mutating func reset() { records = [] }

    private var delays: [Double] { records.compactMap(\.delaySeconds).sorted() }

    var medianSeconds: Double? {
        let sorted = delays
        guard !sorted.isEmpty else { return nil }
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }

    var worstSeconds: Double? { delays.last }

    // MARK: - Log lines

    /// `Double-tap test #3: strap 1765969200, received +1.4 s, notified +1.5 s`
    static func logLine(number: Int, record: DoubleTapRecord) -> String {
        let strap = record.strapTs.map(String.init) ?? "none"
        return "Double-tap test #\(number): strap \(strap), received \(signed(record.delaySeconds)), "
            + "notified \(signed(record.notifiedDelaySeconds))"
    }

    /// `Double-tap test: 20 taps, median 1.2 s, worst 6.8 s`
    var summaryLine: String {
        "Double-tap test: \(count) taps, median \(Self.plain(medianSeconds)), worst \(Self.plain(worstSeconds))"
    }

    /// `Median 0.6 s · worst 2.1 s`, the Strap test › Double-tap result line.
    var delaysLine: String { "Median \(Self.plain(medianSeconds)) · worst \(Self.plain(worstSeconds))" }

    private static func signed(_ seconds: Double?) -> String {
        guard let seconds else { return "n/a" }
        return String(format: "%+.1f s", seconds)
    }

    private static func plain(_ seconds: Double?) -> String {
        guard let seconds else { return "n/a" }
        return String(format: "%.1f s", seconds)
    }
}
