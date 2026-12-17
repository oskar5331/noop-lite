import Foundation

/// The workout graph's "Dynamic" range: recent time is wider, older time gently squeezed by a power curve.
/// Position from the right edge is `(age / W)^exponent` with `W = max(minWindowSeconds, session length)`.
/// Every second shrinks a little as it ages and no stretch is crushed, so old efforts keep their shape
/// (Oskar's reference: a scrolling memory graph; "1 min at the middle" squeezed far too hard). Before `W`
/// seconds have passed the data fills only the right part of the graph, on purpose.
struct WorkoutDynamicAxis: LiveTimeAxis {
    /// The window never gets shorter than this (8 minutes), so a fresh workout starts with the same curve.
    static let minWindowSeconds = 480
    /// Power-curve exponent: 1 is linear, smaller squeezes older time harder. 0.65 matches the reference
    /// graph (a 45 min session puts about 15 min ago at the middle). Shown on the "Dynamic graph attributes" page.
    static let exponent = 0.65
    /// Candidate tick minutes, in order; ones too close together are skipped.
    static let tickMinutes = [1, 2, 4, 8, 15, 30, 60, 120, 240, 480]

    /// Window length for a session that has run `elapsedSeconds`.
    static func windowSeconds(elapsed elapsedSeconds: Int) -> Int {
        max(minWindowSeconds, elapsedSeconds)
    }

    /// Share of the width from the right edge (0 = now, 1 = the window's start) for a point `age` seconds old.
    static func fraction(age: Double, window: Int) -> Double {
        let ratio = min(1, max(0, age / Double(window)))
        return pow(ratio, exponent)
    }

    func plot(_ values: [Double?], widthPt: Double) -> LivePlot? {
        guard !values.isEmpty else { return nil }
        let window = Self.windowSeconds(elapsed: values.count)
        return LivePlotBuilder.build(values, window: window, widthPt: widthPt, tickMinutes: Self.tickMinutes) {
            Self.fraction(age: $0, window: window)
        }
    }
}
