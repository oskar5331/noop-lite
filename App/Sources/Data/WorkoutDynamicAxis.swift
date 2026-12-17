import Foundation

/// The workout graph's "Dynamic" range: recent time is wide, older time squeezed by a power curve.
/// Position from the right edge is `(age / W)^p` with `W = max(minWindowSeconds, session length)`, and `p`
/// puts a 60 s age exactly in the middle, so the last minute gets half the width. Before `W` seconds have
/// passed the data fills only the right part of the graph, on purpose.
struct WorkoutDynamicAxis: LiveTimeAxis {
    /// The window never gets shorter than this (8 minutes), so a fresh workout starts with the same curve.
    static let minWindowSeconds = 480
    /// This age sits at the middle of the graph.
    static let midpointAgeSeconds = 60.0
    /// Candidate tick minutes, in order; ones too close together are skipped.
    static let tickMinutes = [1, 2, 4, 8, 15, 30, 60, 120, 240, 480]

    /// Window length for a session that has run `elapsedSeconds`.
    static func windowSeconds(elapsed elapsedSeconds: Int) -> Int {
        max(minWindowSeconds, elapsedSeconds)
    }

    /// The exponent that maps `midpointAgeSeconds` to 0.5: ln(0.5) / ln(60 / W). Above 0 and below 1 for W > 60.
    static func exponent(window: Int) -> Double {
        log(0.5) / log(midpointAgeSeconds / Double(window))
    }

    /// Share of the width from the right edge (0 = now, 1 = the window's start) for a point `age` seconds old.
    static func fraction(age: Double, window: Int) -> Double {
        let ratio = min(1, max(0, age / Double(window)))
        return pow(ratio, exponent(window: window))
    }

    func plot(_ values: [Double?], widthPt: Double) -> LivePlot? {
        guard !values.isEmpty else { return nil }
        let window = Self.windowSeconds(elapsed: values.count)
        return LivePlotBuilder.build(values, window: window, widthPt: widthPt, tickMinutes: Self.tickMinutes) {
            Self.fraction(age: $0, window: window)
        }
    }
}
