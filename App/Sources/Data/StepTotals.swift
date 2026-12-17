import Foundation
import WhoopProtocol

/// Steps from the WHOOP 5/MG cumulative u16 step counter (`StepSample.counter`). Pure, unit-tested.
///
/// The counter only ever counts up and wraps at 65 536. A delta far larger than a person can walk
/// between two consecutive records is a counter reset (reboot, re-pair), not steps, and is skipped.
/// APPROXIMATE, like the counter itself (#78).
public enum StepTotals {
    public static let counterModulus = 65_536
    /// Largest believable delta between two consecutive records.
    public static let maxPlausibleDelta = 2_000

    /// Total steps over `samples` (any order; sorted by ts here).
    public static func total(_ samples: [StepSample]) -> Int {
        let s = samples.sorted { $0.ts < $1.ts }
        guard s.count >= 2 else { return 0 }
        var sum = 0
        for i in 1..<s.count {
            var delta = s[i].counter - s[i - 1].counter
            if delta < 0 { delta += counterModulus }
            if delta <= maxPlausibleDelta { sum += delta }
        }
        return sum
    }
}
