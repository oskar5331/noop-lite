import Foundation
import WhoopProtocol

/// Strap test probe (Settings → Experiments → Strap test). A small, opt-in set of actions for
/// checking on a real WHOOP 5.0 what the protocol docs can't confirm: does a stored alarm physically
/// wake you, does the strap report double-tap, how do different buzz counts feel.
///
/// Scope rule (AGENTS.md): the probe only sends commands the app already uses and the 5/MG send
/// allowlist already admits (haptics, alarm set/get/disable). It adds no new opcodes and never writes
/// device config. Every action leaves a "Probe:" line in the strap log so a shared log tells the story.
enum StrapProbe {
    /// Largest buzz count the probe sends. Upstream never sent more than 5; x8 wedged a 5.0 buzzing.
    static let maxBuzzLoops = 5
    /// Buzz counts offered on the Strap test screen.
    static let buzzChoices = [1, 2, 3, 5]

    /// Minutes ahead the test alarm is armed.
    static let testAlarmLeadMinutes = 2

    /// The test alarm's fire time: `lead` minutes from `now`, on a whole minute so it is easy to watch.
    static func testAlarmDate(now: Date = Date(), leadMinutes: Int = testAlarmLeadMinutes,
                              calendar: Calendar = .current) -> Date {
        let ahead = now.addingTimeInterval(TimeInterval(max(1, leadMinutes) * 60))
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: ahead)
        return calendar.date(from: comps) ?? ahead
    }
}

@MainActor
extension AppModel {
    func probeBuzz(loops: Int) { ble.buzzStrap(loops: loops) }

    /// Arms the strap's alarm slot for ~2 minutes from now. This REPLACES the daily alarm on the strap
    /// until `probeRestoreDailyAlarm()` runs or the strap reconnects with the daily alarm on.
    func probeAlarmSoon() {
        let when = StrapProbe.testAlarmDate()
        live.append(log: Self.stamped("Probe: test alarm requested for \(Self.logTimeFormatter.string(from: when))"))
        ble.armStrapAlarm(at: when)
        ble.getStrapAlarm()
        confirmToStrap("test alarm armed")
    }

    /// Restart the strap. Clears a wedged haptic (2026-12-16: a x8 buzz kept running for minutes).
    func probeReboot() {
        live.append(log: Self.stamped("Probe: reboot requested"))
        ble.rebootStrap()
    }

    func probeReadAlarm() {
        live.append(log: Self.stamped("Probe: alarm readback requested"))
        ble.getStrapAlarm()
    }

    func probeDisarm() {
        live.append(log: Self.stamped("Probe: alarm disarm requested"))
        ble.disableStrapAlarm()
        confirmToStrap("alarm disarmed")
    }

    /// Put the strap back on the user's daily alarm setting (arm it, or disarm if it is off).
    func probeRestoreDailyAlarm() {
        live.append(log: Self.stamped("Probe: restoring the daily alarm setting"))
        applySmartAlarm()
        confirmToStrap("daily alarm restored")
    }
}
