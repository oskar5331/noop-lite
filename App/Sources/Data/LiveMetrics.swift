import Foundation
import WhoopProtocol

/// Pure helpers behind the Live screen (noop-lite continuous sync). No BLE, no store, unit-tested.
public enum LiveMetrics {

    public struct HRPoint: Equatable, Sendable {
        public let at: Date
        public let bpm: Int
        public init(at: Date, bpm: Int) { self.at = at; self.bpm = bpm }
    }

    /// Append `p` and drop points older than `window` seconds before it.
    public static func appending(_ p: HRPoint, to points: [HRPoint], window: TimeInterval) -> [HRPoint] {
        var out = points.filter { p.at.timeIntervalSince($0.at) <= window }
        out.append(p)
        return out
    }

    /// RMSSD (ms) over consecutive R-R intervals. Pairs whose difference exceeds 20 % of the earlier
    /// beat are skipped as artefacts (a missed or extra beat), the usual simple filter. nil below
    /// `minPairs` usable pairs.
    public static func rmssd(_ rrMs: [Int], minPairs: Int = 10) -> Double? {
        var sum = 0.0, n = 0
        for i in 1..<max(1, rrMs.count) {
            let a = rrMs[i - 1], b = rrMs[i]
            guard a >= 300, a <= 2000, b >= 300, b <= 2000 else { continue }
            let d = Double(b - a)
            guard abs(d) <= 0.2 * Double(a) else { continue }
            sum += d * d; n += 1
        }
        guard n >= minPairs else { return nil }
        return (sum / Double(n)).squareRoot()
    }

    /// Movement intensity for one second of IMU samples: mean |‖a‖ − 1 g|, in g. About 0 at rest,
    /// roughly 0.05–0.3 walking, higher for vigorous movement.
    public static func motionIntensity(_ samples: [RawImuSample]) -> Double {
        guard !samples.isEmpty else { return 0 }
        let total = samples.reduce(0.0) { acc, s in
            acc + abs((s.ax * s.ax + s.ay * s.ay + s.az * s.az).squareRoot() - 1.0)
        }
        return total / Double(samples.count)
    }

    /// Measured sample rate from recent frame arrivals (each frame = `samplesPerFrame` samples), over
    /// the span between the first and last arrival, within to the last 5 s. nil until two frames arrived.
    public static func samplesPerSecond(frameArrivals: [Date], samplesPerFrame: Int, now: Date) -> Int? {
        let recent = frameArrivals.filter { now.timeIntervalSince($0) <= 5 }
        guard recent.count >= 2, let first = recent.first, let last = recent.last else { return nil }
        let span = last.timeIntervalSince(first)
        guard span > 0.5 else { return nil }
        return Int((Double((recent.count - 1) * samplesPerFrame) / span).rounded())
    }
}
