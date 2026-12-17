import Foundation

/// How continuous the stored heart-rate timeline is over a window (noop-lite continuous sync, option D).
///
/// Live beats and history offload land in the same `hrSample` table, keyed (deviceId, ts), so a second
/// that both deliver is stored once; R-R reads pick one source per hour. What is left to show is where
/// the timeline still has holes. Pure and unit-tested.
public enum HRCoverage {

    public struct Summary: Equatable, Sendable {
        /// Minutes of the window with at least one HR sample.
        public let coveredMinutes: Int
        public let totalMinutes: Int
        /// Longest stretch with no sample, in minutes (0 when fully covered).
        public let longestGapMinutes: Int
        /// Number of gaps longer than `gapMinutes`.
        public let gapCount: Int
        public var percent: Int { totalMinutes == 0 ? 0 : Int((Double(coveredMinutes) / Double(totalMinutes) * 100).rounded()) }
    }

    /// `timestamps`: unix seconds of HR samples (any order). Window is [from, to). A gap is a run of
    /// empty minutes at least `gapMinutes` long.
    public static func summarize(timestamps: [Int], from: Int, to: Int, gapMinutes: Int = 5) -> Summary {
        let total = max(0, (to - from) / 60)
        guard total > 0 else { return Summary(coveredMinutes: 0, totalMinutes: 0, longestGapMinutes: 0, gapCount: 0) }
        var minutes = [Bool](repeating: false, count: total)
        for ts in timestamps where ts >= from && ts < to {
            let m = (ts - from) / 60
            if m < total { minutes[m] = true }
        }
        var covered = 0, longest = 0, run = 0, gaps = 0
        func closeRun() {
            if run >= gapMinutes { gaps += 1 }
            longest = max(longest, run)
            run = 0
        }
        for hit in minutes {
            if hit { covered += 1; closeRun() } else { run += 1 }
        }
        closeRun()
        return Summary(coveredMinutes: covered, totalMinutes: total, longestGapMinutes: longest, gapCount: gaps)
    }
}
