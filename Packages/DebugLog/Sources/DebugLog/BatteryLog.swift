import Foundation

/// One look at both batteries, taken at a sync or at a battery test's start or end.
public struct BatteryReading: Codable, Equatable {
    /// Phone charge 0...100 from iOS, nil when iOS reports it unknown (simulator, monitoring off).
    public var phonePct: Int?
    public var phoneCharging: Bool
    /// Strap charge as the strap reports it (whole percent in practice), nil before the first report.
    public var strapPct: Double?
    /// Strap battery voltage; kept because whole percent is coarse over one day (battery test plan).
    public var strapMv: Int?
    /// Whether live heart rate is wanted right now (mode Always, app open, or a workout).
    public var liveHr: Bool

    public init(phonePct: Int?, phoneCharging: Bool, strapPct: Double?, strapMv: Int?, liveHr: Bool) {
        self.phonePct = phonePct
        self.phoneCharging = phoneCharging
        self.strapPct = strapPct
        self.strapMv = strapMv
        self.liveHr = liveHr
    }
}

/// The `Battery:` debug-log line written at every sync (battery test plan, 2026-12-19).
public enum BatteryLog {
    public static func line(_ r: BatteryReading, mode: String) -> String {
        "Battery: phone=\(phone(r)) strap=\(percent(r.strapPct)) \(millivolts(r.strapMv))"
            + " liveHR=\(r.liveHr ? "on" : "off") mode=\(mode)"
    }

    static func phone(_ r: BatteryReading) -> String {
        guard let pct = r.phonePct else { return "--" }
        return "\(pct)%" + (r.phoneCharging ? " charging" : "")
    }

    static func percent(_ pct: Double?) -> String {
        guard let pct, pct.isFinite else { return "--" }
        return "\(Int(pct.rounded()))%"
    }

    static func millivolts(_ mv: Int?) -> String { mv.map { "\($0)mV" } ?? "--mV" }
}

/// A running battery test: start reading plus the live HR time counted so far. Codable so it survives
/// an app relaunch during the 24 h run. Pure; every call takes `now`.
public struct BatteryTestRun: Codable, Equatable {
    /// Below this a per-hour rate is noise (whole-percent readings), so it is printed as "--".
    public static let minRateHours: Double = 0.25
    static let secondsPerHour: Double = 3600

    public private(set) var startedAt: Date
    public private(set) var start: BatteryReading
    public private(set) var liveSeconds: TimeInterval = 0
    public private(set) var lastSampleAt: Date
    public private(set) var lastLive: Bool
    /// Set once the phone is seen charging; a charged phone makes the phone drop meaningless.
    public private(set) var phoneCharged: Bool
    /// Mode at Start; a run that switched mode says so in the summary, since its rate mixes both.
    public private(set) var startMode: String

    public init(now: Date, start: BatteryReading, mode: String) {
        startedAt = now
        self.start = start
        startMode = mode
        lastSampleAt = now
        lastLive = start.liveHr
        phoneCharged = start.phoneCharging
    }

    /// Counts the time since the last sample as live when live HR was on at that sample.
    /// A clock that steps back adds nothing. Time the app was killed counts at the state it was killed
    /// in (nothing runs to note a change then), which is right for Always and close enough otherwise.
    public mutating func sample(_ r: BatteryReading, now: Date) {
        if lastLive { liveSeconds += max(0, now.timeIntervalSince(lastSampleAt)) }
        lastSampleAt = max(lastSampleAt, now)
        lastLive = r.liveHr
        if r.phoneCharging { phoneCharged = true }
    }

    public func hours(now: Date) -> Double { max(0, now.timeIntervalSince(startedAt)) / Self.secondsPerHour }

    /// Drop per hour (positive = battery went down), nil when either end is unknown or the run is too short.
    public static func dropPerHour(from start: Double?, to end: Double?, hours: Double) -> Double? {
        guard let start, let end, hours >= minRateHours else { return nil }
        return (start - end) / hours
    }

    /// The summary for the end reading; call `sample` with the same reading first.
    public func summary(end: BatteryReading, now: Date, mode: String) -> String {
        let h = hours(now: now)
        let strapRate = Self.dropPerHour(from: start.strapPct, to: end.strapPct, hours: h)
        let phoneRate = Self.dropPerHour(from: start.phonePct.map(Double.init), to: end.phonePct.map(Double.init), hours: h)
        return "BATTERY TEST END: hours=\(Self.oneDecimal(h))"
            + " strapDropPerHour=\(Self.rate(strapRate)) phoneDropPerHour=\(Self.rate(phoneRate))"
            + " liveHrHours=\(Self.oneDecimal(liveSeconds / Self.secondsPerHour))"
            + " | strap \(BatteryLog.percent(start.strapPct))→\(BatteryLog.percent(end.strapPct))"
            + " \(BatteryLog.millivolts(start.strapMv))→\(BatteryLog.millivolts(end.strapMv))"
            + ", phone \(BatteryLog.phone(start))→\(BatteryLog.phone(end))"
            + (phoneCharged ? " (phone was charged during the test)" : "")
            + ", mode=\(startMode == mode ? mode : "\(startMode)→\(mode)")"
    }

    static func oneDecimal(_ v: Double) -> String { String(format: "%.1f", v) }

    static func rate(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "--" }
        return String(format: "%.2f%%", v)
    }
}
