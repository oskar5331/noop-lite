import Foundation

// Pure logic behind the Glance screens (Now ring, Night chart, Alarm days, Live ranges, export
// range). No SwiftUI, no BLE, no store: unit-tested in AppTests/GlanceLogicTests.

// MARK: - Now ring

/// What the ring around the heart rate on Now tracks (Settings → "Ring around heart rate").
enum RingTracker: String, CaseIterable, Identifiable {
    case steps, battery, coverage, none
    var id: String { rawValue }

    var title: String {
        switch self {
        case .steps: return "Steps"
        case .battery: return "Battery"
        case .coverage: return "Heart rate coverage"
        case .none: return "None"
        }
    }
}

enum RingProgress {
    /// `value / goal`, clamped to 0...1; 0 when either is missing or the goal isn't positive.
    static func fraction(_ value: Double?, goal: Double) -> Double {
        guard let value, goal > 0, value.isFinite else { return 0 }
        return min(max(value / goal, 0), 1)
    }

    /// Ring fill and the caption under the heart rate for one tracker.
    static func ring(for tracker: RingTracker, steps: Int?, stepGoal: Int, batteryPct: Double?,
                     coveragePct: Int?) -> (fraction: Double, caption: String?) {
        switch tracker {
        case .steps:
            let s = steps.map(Self.grouped) ?? "--"
            return (fraction(steps.map(Double.init), goal: Double(stepGoal)), "\(s) / \(grouped(stepGoal)) steps")
        case .battery:
            return (fraction(batteryPct, goal: 100), batteryPct.map { "\(Int($0.rounded()))% battery" })
        case .coverage:
            return (fraction(coveragePct.map(Double.init), goal: 100),
                    coveragePct.map { "Heart rate \($0)% of today" })
        case .none:
            return (0, nil)
        }
    }

    static func grouped(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }
}

// MARK: - Alarm repeat days

/// Repeat days for the silent alarm, as `Calendar` weekdays (1 = Sunday … 7 = Saturday), the form
/// `AppModel.nextSmartAlarmDate(minutes:weekdays:)` takes. Never empty: every day is all seven.
enum AlarmDays {
    static let all: Set<Int> = Set(1...7)
    /// Monday first, as the Alarm screen shows them.
    static let displayOrder = [2, 3, 4, 5, 6, 7, 1]

    static func letter(_ weekday: Int) -> String {
        ["S", "M", "T", "W", "T", "F", "S"][(weekday - 1) % 7]
    }

    static func name(_ weekday: Int) -> String {
        ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][(weekday - 1) % 7]
    }

    /// Flip one day; turning off the last remaining day is refused (the set never goes empty).
    static func toggled(_ day: Int, in days: Set<Int>) -> Set<Int> {
        guard (1...7).contains(day) else { return days }
        var out = days
        if out.contains(day) {
            guard out.count > 1 else { return days }
            out.remove(day)
        } else {
            out.insert(day)
        }
        return out
    }

    /// Read back what `encode` stored. Missing, malformed or empty → every day.
    static func decode(_ stored: Any?) -> Set<Int> {
        guard let arr = stored as? [Int] else { return all }
        let valid = Set(arr.filter { (1...7).contains($0) })
        return valid.isEmpty ? all : valid
    }

    static func encode(_ days: Set<Int>) -> [Int] { days.sorted() }
}

enum AlarmText {
    /// "in 14 h 2 min", "in 45 min", "in 3 h", "in 1 min" (rounded up to the next minute).
    static func countdown(from now: Date, to fire: Date) -> String {
        let minutes = max(1, Int((fire.timeIntervalSince(now) / 60).rounded(.up)))
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "in \(m) min" }
        if m == 0 { return "in \(h) h" }
        return "in \(h) h \(m) min"
    }

    /// "06:45" for minutes after midnight.
    static func clock(_ minutes: Int) -> String {
        String(format: "%02d:%02d", (minutes / 60) % 24, minutes % 60)
    }
}

// MARK: - Night

/// One bar of the 7-night chart (oldest first). Values are nil for a night with no data.
struct NightBar: Equatable, Identifiable {
    let day: String
    let letter: String
    let sleepSeconds: Int?
    let restingHR: Int?
    let hrvRmssd: Double?
    var id: String { day }
}

enum NightSeries {
    /// The seven nights ending on `lastDay` (that night's `NightSummary.day`), oldest first, with
    /// nights missing from `nights` filled in as empty bars.
    static func lastSeven(_ nights: [NightSummary], endingOn lastDay: Date,
                          calendar: Calendar = .current) -> [NightBar] {
        let byDay = Dictionary(nights.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        return (0..<7).reversed().compactMap { back -> NightBar? in
            guard let d = calendar.date(byAdding: .day, value: -back, to: lastDay) else { return nil }
            let c = calendar.dateComponents([.year, .month, .day], from: d)
            // Same key format as `Repository.dayKey` / `NightSummary.day`.
            let key = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
            let n = byDay[key]
            return NightBar(day: key, letter: AlarmDays.letter(calendar.component(.weekday, from: d)),
                            sleepSeconds: n?.sleepSeconds, restingHR: n?.restingHR, hrvRmssd: n?.hrvRmssd)
        }
    }

    /// Mean sleep over the bars that have a value; nil when none do.
    static func averageSleep(_ bars: [NightBar]) -> Int? {
        let v = bars.compactMap(\.sleepSeconds).filter { $0 > 0 }
        guard !v.isEmpty else { return nil }
        return v.reduce(0, +) / v.count
    }

    /// "7h 12m"; "--" for nil.
    static func duration(_ seconds: Int?) -> String {
        guard let s = seconds else { return "--" }
        return "\(s / 3600)h \(String(format: "%02d", (s % 3600) / 60))m"
    }
}

// MARK: - Live ranges

/// How the Live graph maps time onto its x axis. A strategy, so a non-linear range (the "Squeezed"
/// range being designed separately) can be added as another `LiveRange` case with its own axis
/// without touching the chart.
protocol LiveTimeAxis {
    /// Points the chart should draw at `now`.
    func visible(_ points: [LiveMetrics.HRPoint], now: Date) -> [LiveMetrics.HRPoint]
    /// The x-axis domain at `now`.
    func domain(now: Date) -> ClosedRange<Date>
}

/// Plain sliding window: the last `seconds`, evenly spaced.
struct LinearTimeAxis: LiveTimeAxis {
    let seconds: TimeInterval
    func visible(_ points: [LiveMetrics.HRPoint], now: Date) -> [LiveMetrics.HRPoint] {
        points.filter { now.timeIntervalSince($0.at) <= seconds }
    }
    func domain(now: Date) -> ClosedRange<Date> { now.addingTimeInterval(-seconds)...now }
}

/// The Live screen's range picker. Add new ranges (e.g. `.squeezed`) here.
enum LiveRange: String, CaseIterable, Identifiable {
    case fiveMinutes, tenMinutes
    var id: String { rawValue }

    var title: String {
        switch self {
        case .fiveMinutes: return "5 min"
        case .tenMinutes: return "10 min"
        }
    }

    var axis: any LiveTimeAxis {
        switch self {
        case .fiveMinutes: return LinearTimeAxis(seconds: 300)
        case .tenMinutes: return LinearTimeAxis(seconds: 600)
        }
    }
}

enum MotionText {
    static func label(_ g: Double?) -> String {
        guard let g else { return "--" }
        switch g {
        case ..<0.03: return "Still"
        case ..<0.15: return "Light"
        case ..<0.4: return "Moving"
        default: return "Vigorous"
        }
    }
}

// MARK: - Export

enum ExportRange: String, CaseIterable, Identifiable {
    case week, month, quarter, all
    var id: String { rawValue }

    var title: String {
        switch self {
        case .week: return "Last 7 days"
        case .month: return "Last 30 days"
        case .quarter: return "Last 90 days"
        case .all: return "Everything"
        }
    }

    /// Days passed to `Repository.export(_:days:)`. "Everything" reaches back far enough to cover any
    /// store this app can hold.
    var days: Int {
        switch self {
        case .week: return 7
        case .month: return 30
        case .quarter: return 90
        case .all: return 3_650
        }
    }
}

// MARK: - Now status

enum GlanceText {
    /// "just now", "4 min ago", "2 h ago", "3 d ago"; "Never" without a sync.
    static func ago(_ t: TimeInterval?, now: Date) -> String {
        guard let t else { return "Never" }
        let s = max(0, Int(now.timeIntervalSince1970 - t))
        if s < 60 { return "just now" }
        if s < 3_600 { return "\(s / 60) min ago" }
        if s < 86_400 { return "\(s / 3_600) h ago" }
        return "\(s / 86_400) d ago"
    }

    /// Short link state for the Now header.
    static func link(connected: Bool, encryptedBond: Bool) -> String {
        if connected && encryptedBond { return "Connected" }
        if connected { return "Connected, not paired" }
        return "Not connected"
    }
}
