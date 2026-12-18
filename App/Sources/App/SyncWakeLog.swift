import Foundation

/// What woke (or resumed) the app, for the background-sync log.
enum WakeSource: String {
    case bgRefresh, strapEvent, connect, hrPacket, foreground
}

/// Pure bookkeeping behind the background-sync log lines: one line per wake with the time since the
/// last completed sync, the gap between strap EVENT packets, and each offload's duration, rows and
/// strap battery. Takes `now` everywhere; `BackgroundSync` feeds it and appends the lines.
///
/// Volume is bounded on purpose: HR packets only produce a line when they resume a suspended app, so a
/// held-open live stream (one packet a second) logs nothing.
struct SyncWakeLog {
    /// iOS suspends a backgrounded app about 10 s after its last work; a packet that arrives after a
    /// longer silence is the strap waking us, not a continuing stream.
    static let resumeGapSeconds: TimeInterval = 15
    /// UIKit reports `backgroundTimeRemaining` as Double.greatestFiniteMagnitude when unlimited; anything
    /// past a day is printed as "unbounded" (and never converted to Int, which would trap).
    static let unboundedSeconds: TimeInterval = 24 * 60 * 60

    private(set) var lastActivityAt: Date?
    private(set) var lastStrapEventAt: Date?
    private(set) var offloadStartedAt: Date?

    /// Notes one wake and returns its log line, or nil when this wake isn't worth a line.
    /// `lastSyncAt` is when the last offload completed (LiveState.lastSyncedAt).
    mutating func wake(_ source: WakeSource, now: Date, inBackground: Bool,
                       liveHrInBackground: Bool, lastSyncAt: Date?) -> String? {
        let idleGap = lastActivityAt.map { now.timeIntervalSince($0) }
        lastActivityAt = now
        var eventGap: TimeInterval?
        if source == .strapEvent {
            eventGap = lastStrapEventAt.map { now.timeIntervalSince($0) }
            lastStrapEventAt = now
        }
        guard Self.shouldLog(source, idleGap: idleGap, inBackground: inBackground,
                             liveHrInBackground: liveHrInBackground) else { return nil }
        var line = "Wake: source=\(source.rawValue) bg=\(inBackground ? "yes" : "no")"
            + " sinceSync=\(Self.seconds(lastSyncAt.map { now.timeIntervalSince($0) }))"
        if source == .strapEvent { line += " eventGap=\(Self.seconds(eventGap))" }
        return line
    }

    /// Foreground, BG refresh and connect wakes are rare, so always logged. Strap events (~every 90 s
    /// per upstream) are logged each time while live HR is off in the background, which is the check
    /// the owner asked for; otherwise they and HR packets log only when they resume a suspended app.
    static func shouldLog(_ source: WakeSource, idleGap: TimeInterval?, inBackground: Bool,
                          liveHrInBackground: Bool) -> Bool {
        let resumed = inBackground && (idleGap ?? .infinity) >= resumeGapSeconds
        switch source {
        case .bgRefresh, .connect, .foreground: return true
        case .strapEvent: return !liveHrInBackground || resumed
        case .hrPacket: return resumed
        }
    }

    mutating func offloadStarted(now: Date, inBackground: Bool, batteryPct: Double?, lastSyncAt: Date?) -> String {
        offloadStartedAt = now
        return "Sync: offload started bg=\(inBackground ? "yes" : "no")"
            + " sinceSync=\(Self.seconds(lastSyncAt.map { now.timeIntervalSince($0) }))"
            + " battery=\(Self.percent(batteryPct))"
    }

    mutating func offloadEnded(now: Date, rows: Int, batteryPct: Double?) -> String {
        let duration = offloadStartedAt.map { now.timeIntervalSince($0) }
        offloadStartedAt = nil
        return "Sync: offload ended after \(Self.seconds(duration)) rows=\(rows) battery=\(Self.percent(batteryPct))"
    }

    /// Whole seconds, or "--" when there is nothing to measure from yet.
    static func seconds(_ interval: TimeInterval?) -> String {
        guard let interval, interval.isFinite else { return "--" }
        guard abs(interval) < unboundedSeconds else { return "unbounded" }
        return "\(Int(interval.rounded()))s"
    }

    static func percent(_ pct: Double?) -> String {
        guard let pct, pct.isFinite else { return "--" }
        return "\(Int(pct.rounded()))%"
    }
}
