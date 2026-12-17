import Foundation
import Combine

/// Strap test "Double-tap test": for each double-tap, how late did the phone hear about it, and how
/// late did the local notification land. No SwiftUI and no clock reads: callers pass the times in.
@MainActor
final class DoubleTapTest: ObservableObject {
    static let defaultsKey = "noopLite.doubleTapTest"

    @Published var isOn: Bool {
        didSet { defaults.set(isOn, forKey: Self.defaultsKey) }
    }
    @Published private(set) var summary = DoubleTapDelaySummary()

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        isOn = defaults.bool(forKey: Self.defaultsKey)
    }

    /// Stores the tap and returns its number (1-based, this run).
    func record(strapTs: Int?, receivedAt: Date) -> Int {
        summary.add(DoubleTapRecord(strapTs: strapTs, receivedAt: receivedAt, notifiedAt: nil))
        return summary.count
    }

    /// `at` is nil when the notification could not be posted.
    func noteNotified(number: Int, at date: Date?) {
        guard let date else { return }
        summary.noteNotified(number: number, at: date)
    }

    func reset() { summary.reset() }

    /// `Probe: Double-tap test #3: strap …, received +1.4 s, notified +1.5 s`
    func tapLogLine(number: Int) -> String? {
        guard summary.records.indices.contains(number - 1) else { return nil }
        return "Probe: " + DoubleTapDelaySummary.logLine(number: number, record: summary.records[number - 1])
    }

    /// `Probe: Double-tap test: 20 taps, median 1.2 s, worst 6.8 s`
    var summaryLogLine: String { "Probe: " + summary.summaryLine }
}
