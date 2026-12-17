import Foundation

/// The workout recording screen's graph ranges. "Dynamic" squeezes older time (`WorkoutDynamicAxis`); the
/// others are the same plain windows the Live screen uses.
enum WorkoutGraphRange: CaseIterable {
    case dynamic, fiveMinutes, tenMinutes

    var title: String {
        switch self {
        case .dynamic: return "Dynamic"
        case .fiveMinutes: return "5 min"
        case .tenMinutes: return "10 min"
        }
    }

    /// A fresh axis for this range.
    func makeAxis() -> any LiveTimeAxis {
        switch self {
        case .dynamic: return WorkoutDynamicAxis()
        case .fiveMinutes: return LiveRange.fiveMinutes.makeAxis()
        case .tenMinutes: return LiveRange.tenMinutes.makeAxis()
        }
    }
}
