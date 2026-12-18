import Foundation
import WhoopProtocol

/// Heart-rate continuity of a recorded workout, for the Phase 1 strap test.
struct WorkoutFacts: Equatable {
    /// The Phase 1 pass criterion: no heart-rate gap over 5 s.
    static let gapThresholdSeconds = 5

    let sampleCount: Int
    let maxGapSeconds: Int
    let gapsOverThreshold: Int

    /// Samples may arrive unsorted; gaps are measured between neighbours in time order.
    static func compute(_ samples: [HRSample]) -> WorkoutFacts {
        let times = samples.map(\.ts).sorted()
        var maxGap = 0
        var over = 0
        for (previous, next) in zip(times, times.dropFirst()) {
            let gap = next - previous
            maxGap = max(maxGap, gap)
            if gap > gapThresholdSeconds { over += 1 }
        }
        return WorkoutFacts(sampleCount: times.count, maxGapSeconds: maxGap, gapsOverThreshold: over)
    }

    /// "160 HR samples, max gap 42 s, gaps over 5 s: 15".
    var summary: String {
        "\(sampleCount) HR samples, max gap \(maxGapSeconds) s, gaps over \(Self.gapThresholdSeconds) s: \(gapsOverThreshold)"
    }

    var logLine: String { "Workout: " + summary }
}
