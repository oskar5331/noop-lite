import Foundation

/// Where the strap is worn for a workout; stored with the workout so HR quality can be compared.
enum WorkoutPlacement: String, CaseIterable, Codable {
    case leftWrist, rightWrist, upperArm, other

    var displayName: String {
        switch self {
        case .leftWrist: return "Left wrist"
        case .rightWrist: return "Right wrist"
        case .upperArm: return "Upper arm"
        case .other: return "Other"
        }
    }
}

/// The workout setup page: what the user picks before Start. Remembered between workouts.
struct WorkoutSetup: Equatable, Codable {
    /// Below 10 s a rest timer buzzes before the user has put the weights down; above 10 min it is
    /// a different kind of break. 5 s steps keep the stepper short to tap through.
    static let restMinSeconds = 10
    static let restMaxSeconds = 600
    static let restStepSeconds = 5

    var placement: WorkoutPlacement = .leftWrist
    var heavyData = false
    var buzzOnStartEnd = false
    var doubleTapMarks = true
    var restTimerOn = false
    /// Nil on first use; afterwards the last value the user confirmed.
    var restSeconds: Int?

    /// The rest timer needs a duration before the workout can start.
    var canStart: Bool { !(restTimerOn && restSeconds == nil) }

    static func clampedRestSeconds(_ seconds: Int) -> Int {
        min(max(seconds, restMinSeconds), restMaxSeconds)
    }

    /// Quick start: the last-used placement, no activity picked.
    static func quickStart(_ defaults: UserDefaults) -> WorkoutSetup { load(defaults) }

    // MARK: - Persistence

    private enum Key {
        static let placement = "noopLite.workout.placement"
        static let heavyData = "noopLite.workout.heavyData"
        static let buzzOnStartEnd = "noopLite.workout.buzzOnStartEnd"
        static let doubleTapMarks = "noopLite.workout.doubleTapMarks"
        static let restTimerOn = "noopLite.workout.restTimerOn"
        static let restSeconds = "noopLite.workout.restSeconds"
    }

    static func load(_ defaults: UserDefaults) -> WorkoutSetup {
        var setup = WorkoutSetup()
        if let raw = defaults.string(forKey: Key.placement), let placement = WorkoutPlacement(rawValue: raw) {
            setup.placement = placement
        }
        setup.heavyData = defaults.bool(forKey: Key.heavyData)
        setup.buzzOnStartEnd = defaults.bool(forKey: Key.buzzOnStartEnd)
        if defaults.object(forKey: Key.doubleTapMarks) != nil {
            setup.doubleTapMarks = defaults.bool(forKey: Key.doubleTapMarks)
        }
        setup.restTimerOn = defaults.bool(forKey: Key.restTimerOn)
        if defaults.object(forKey: Key.restSeconds) != nil {
            setup.restSeconds = clampedRestSeconds(defaults.integer(forKey: Key.restSeconds))
        }
        return setup
    }

    func save(_ defaults: UserDefaults) {
        defaults.set(placement.rawValue, forKey: Key.placement)
        defaults.set(heavyData, forKey: Key.heavyData)
        defaults.set(buzzOnStartEnd, forKey: Key.buzzOnStartEnd)
        defaults.set(doubleTapMarks, forKey: Key.doubleTapMarks)
        defaults.set(restTimerOn, forKey: Key.restTimerOn)
        if let restSeconds {
            defaults.set(restSeconds, forKey: Key.restSeconds)
        }
    }
}
