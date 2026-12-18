import Foundation

/// The heart rate graph's single time mark (Oskar's option A, 2026-12-18): it sits on one moment of the
/// session, so it scrolls left with the line, and its label says how long ago that moment was. When it
/// drifts out of the middle zone, the whole-minute moment nearest the middle takes over. Several marks
/// moving at different speeds on a squeezed axis read as noise.
struct DriftingMark: Equatable {
    /// The mark stays while it is inside this share of the width (0 = now, 1 = the window's start).
    static let keepZone: ClosedRange<Double> = 0.3...0.7
    /// Candidate moments are whole minutes since the session's first second.
    static let stepSeconds = 60
    /// The mark keeps this much room from the left label and from "now".
    static let leftClearPt = 62.0
    static let rightClearPt = 44.0

    /// The marked moment, in seconds since the first value; nil until one is picked. (Once the Live
    /// buffer hits its 12 h cap the first value slides, so the mark re-picks; harmless at that scale.)
    private(set) var momentSeconds: Int?

    /// Updates the mark for `count` per-second values (newest last) over the newest `window` seconds and
    /// returns it, or nil when no whole-minute moment fits. `fraction(age)` is the share of the width from
    /// the right edge.
    mutating func update(count: Int, window: Int, widthPt: Double,
                         fraction: (Double) -> Double) -> LiveTick? {
        let width = max(widthPt, 1)
        let newest = count - 1
        func share(_ moment: Int) -> Double { fraction(Double(newest - moment)) }
        func fits(_ moment: Int) -> Bool {
            let age = newest - moment
            guard age >= 0, age < window else { return false }
            let x = width - share(moment) * width
            return x >= Self.leftClearPt && x <= width - Self.rightClearPt
        }
        if let kept = momentSeconds, fits(kept), Self.keepZone.contains(share(kept)) {
            return tick(kept, newest: newest, share: share(kept))
        }
        let first = max(0, newest - window + 1)
        let candidates = stride(from: (first + Self.stepSeconds - 1) / Self.stepSeconds * Self.stepSeconds,
                                through: newest, by: Self.stepSeconds).filter(fits)
        momentSeconds = candidates.min { abs(share($0) - 0.5) < abs(share($1) - 0.5) }
        return momentSeconds.map { tick($0, newest: newest, share: share($0)) }
    }

    private func tick(_ moment: Int, newest: Int, share: Double) -> LiveTick {
        LiveTick(x: 1 - share, label: LivePlotBuilder.agoLabel(newest - moment))
    }
}
