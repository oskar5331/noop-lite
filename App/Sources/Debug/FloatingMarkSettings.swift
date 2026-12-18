import Foundation
import Combine

/// Debug log › Options › Floating Mark button. Off by default (Oskar, 2026-12-18: "I dont want it to be
/// around all the time"); the switch survives relaunch. "Hide until next launch" only lasts this run.
/// The pill's spot (left or right edge, and how far down the screen) is remembered too.
@MainActor
final class FloatingMarkSettings: ObservableObject {
    static let enabledKey = "noopLite.debugFloatingMark"
    static let onRightKey = "noopLite.debugFloatingMarkRight"
    static let heightKey = "noopLite.debugFloatingMarkHeight"
    /// Where the pill first sits: lower right, above the page dots, like the board.
    static let defaultHeightFraction: Double = 0.8
    /// Keeps the pill clear of the status bar and the page dots when dragged to an end.
    static let heightRange: ClosedRange<Double> = 0.1...0.9

    private let defaults: UserDefaults

    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: Self.enabledKey) } }
    @Published var hiddenThisLaunch = false
    /// The last Mark's number this run, shown on the pill (0 before the first mark).
    @Published var lastMarkNumber = 0
    @Published private(set) var onRight: Bool
    @Published private(set) var heightFraction: Double

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.bool(forKey: Self.enabledKey)
        onRight = defaults.object(forKey: Self.onRightKey) as? Bool ?? true
        let stored = defaults.object(forKey: Self.heightKey) as? Double ?? Self.defaultHeightFraction
        heightFraction = min(max(stored, Self.heightRange.lowerBound), Self.heightRange.upperBound)
    }

    /// Shown on screen: switched on and not hidden for this run.
    var isVisible: Bool { enabled && !hiddenThisLaunch }

    /// A drag ended at `point` in a container of `size`: snap to the nearer side edge, keep the height.
    func dropped(at point: CGPoint, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        onRight = point.x >= size.width / 2
        let fraction = Double(point.y / size.height)
        heightFraction = min(max(fraction, Self.heightRange.lowerBound), Self.heightRange.upperBound)
        defaults.set(onRight, forKey: Self.onRightKey)
        defaults.set(heightFraction, forKey: Self.heightKey)
    }
}
