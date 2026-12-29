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

    /// The test alarm's fire time: a full `lead` minutes after `now`, rounded up to the next whole second
    /// (the strap compares whole seconds). It used to truncate to the minute, so a tap at 03:38:44 fired
    /// at 03:40:00, 76 s later instead of 2 minutes (Oskar's log, 2026-12-17).
    static func testAlarmDate(now: Date = Date(), leadMinutes: Int = testAlarmLeadMinutes) -> Date {
        let ahead = now.timeIntervalSince1970 + TimeInterval(max(1, leadMinutes) * secondsPerMinute)
        return Date(timeIntervalSince1970: ahead.rounded(.up))
    }

    static let secondsPerMinute = 60

    /// Slot the Effects test arms; slot 1 stays the daily alarm's.
    static let effectAlarmSlotId: UInt8 = 6

    /// The Effects "arm as alarm" step: slot 6, a full lead after `now`, the custom pattern.
    static func effectAlarmStep(_ steps: [HapticStep], loops: Bool = false, now: Date) -> AlarmSlotStep {
        AlarmSlotStep(slotId: effectAlarmSlotId, fireAt: testAlarmDate(now: now),
                      pattern: .custom(steps: steps, loops: loops), label: "effects")
    }
}

@MainActor
extension AppModel {
    func probeBuzz(loops: Int) { ble.buzzStrap(loops: loops) }

    /// Arms the strap's alarm slot 1 for ~2 minutes from now. It shares the slot test's guard, so the alarm
    /// list is not rewritten over it until the window ends or `probeRestoreDailyAlarm()` runs.
    func probeAlarmSoon() {
        let when = StrapProbe.testAlarmDate()
        live.append(log: Self.stamped("Probe: test alarm requested for \(Self.logTimeFormatter.string(from: when))"))
        let end = when.addingTimeInterval(AlarmSlotTestPlan.endGraceSeconds)
        slotTestActiveUntil = end
        loadedAlarms = nil
        scheduleSlotTestExpiry(at: end)
        ble.armStrapAlarm(at: when)
        ble.getStrapAlarm()
        confirmToStrap("test alarm armed")
    }

    /// Restart the strap. Clears a wedged haptic (2026-12-16: a x8 buzz kept running for minutes).
    func probeReboot() {
        live.append(log: Self.stamped("Probe: reboot requested"))
        ble.rebootStrap()
        loadedAlarms = nil   // a reboot may clear the slots; the next refresh loads the list again
    }

    /// Checks that the app pairs again by itself. Sends nothing to the strap.
    func probeSimulateLostPairing() {
        let started = ble.simulateLostPairing()
        live.append(log: Self.stamped("Probe: simulate lost pairing "
            + (started ? "started, first check within a minute" : "skipped (needs a paired strap and no running sync)")))
    }

    func probeReadAlarm() {
        live.append(log: Self.stamped("Probe: alarm readback requested"))
        ble.getStrapAlarm()
    }

    func probeDisarm() {
        live.append(log: Self.stamped("Probe: alarm disarm requested"))
        ble.disableStrapAlarm()
        loadedAlarms = nil   // the strap no longer holds the list; the next refresh loads it again
        confirmToStrap("alarm disarmed")
    }

    /// Put the strap back on the alarm list (rewrites every slot).
    func probeRestoreDailyAlarm() {
        live.append(log: Self.stamped("Probe: restoring the alarm list"))
        restoreAlarmList(reason: "probe restore")
        confirmToStrap("daily alarm restored")
    }
}

@MainActor
extension AppModel {
    /// Alarm slots test: clears every alarm on the strap (including the daily one), then arms the plan's
    /// slots. The active-until flag keeps the daily alarm logic from wiping them while the test runs.
    func probeRunSlotTest(_ kind: AlarmSlotTestKind) {
        let plan = AlarmSlotTestPlan.make(kind, now: Date())
        live.append(log: Self.stamped("Probe: slot test \(kind.name) start"))
        ble.disableStrapAlarm()
        loadedAlarms = nil   // the strap no longer holds the list; if the app dies mid-test the next launch re-arms it
        slotTestActiveUntil = plan.endDate
        for step in plan.steps {
            let time = Self.logTimeFormatter.string(from: step.fireAt)
            live.append(log: Self.stamped(
                "Probe: slot test plan: slot \(step.slotId) at \(time), \(step.pattern.name) (\(step.label))"))
            ble.armStrapAlarmSlot(step.slotId, at: step.fireAt, pattern: step.pattern, label: step.label)
        }
        live.append(log: Self.stamped(
            "Probe: slot test \(kind.name) running until \(Self.logTimeFormatter.string(from: plan.endDate))"))
        scheduleSlotTestExpiry(at: plan.endDate)
        confirmToStrap("slot test armed")
    }

    /// Ends a test: clears the flag, then rewrites the strap (which clears the test slots first).
    /// The strap's slots no longer match the list, so forget what we thought it held and refill it.
    private func restoreAlarmList(reason: String) {
        cancelSlotTest()
        loadedAlarms = nil
        refreshAlarms(reason: reason)
    }

    /// Puts the alarm list back once the test window has passed, in case Restore is never tapped.
    private func scheduleSlotTestExpiry(at end: Date) {
        slotTestEndTimer?.invalidate()
        let timer = Timer(fire: end.addingTimeInterval(AlarmSlotTestPlan.expiryMarginSeconds), interval: 0,
                          repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.live.append(log: Self.stamped("Probe: slot test window over, restoring the alarm list"))
                self.restoreAlarmList(reason: "slot test window over")
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        slotTestEndTimer = timer
    }

    private func cancelSlotTest() {
        slotTestEndTimer?.invalidate()
        slotTestEndTimer = nil
        slotTestActiveUntil = nil
    }
}

@MainActor
extension AppModel {
    /// Effects: play a custom waveform row now.
    func probeEffectPlay(_ steps: [HapticStep], plays: Int = 1) { ble.playCustomHaptic(steps, plays: plays) }

    /// Buzz patterns: play one candidate message pattern. `context` says where it came from ("button", "blind test 3").
    func probePatternPlay(_ pattern: BuzzPattern, context: String) {
        live.append(log: Self.stamped("Probe: pattern \(pattern.name) (\(context))"))
        ble.playCustomHaptic(pattern.steps, plays: pattern.plays)
    }

    /// Buzz patterns: one line per blind test answer, and one for the final score.
    func probeBlindTestLog(_ line: String) { live.append(log: Self.stamped("Probe: \(line)")) }

    /// Effects: clear every strap alarm, then arm slot 6 two minutes out with the row. Shares the slot
    /// test's active-until guard and expiry timer, so Restore / the expiry restores the alarm list.
    func probeEffectArmAsAlarm(_ steps: [HapticStep], loops: Bool = false, now: Date = Date()) {
        let step = StrapProbe.effectAlarmStep(steps, loops: loops, now: now)
        let end = step.fireAt.addingTimeInterval(AlarmSlotTestPlan.endGraceSeconds)
        live.append(log: Self.stamped(
            "Probe: effect alarm plan: slot \(step.slotId) at \(Self.logTimeFormatter.string(from: step.fireAt)), "
            + HapticStepEncoder.describe(steps) + (loops ? ", loop 30 s" : ", once")))
        ble.disableStrapAlarm()
        loadedAlarms = nil   // as in the slot test: a kill mid-test must not leave the list unarmed
        slotTestActiveUntil = end
        ble.armStrapAlarmSlot(step.slotId, at: step.fireAt, pattern: step.pattern, label: step.label)
        scheduleSlotTestExpiry(at: end)
        confirmToStrap("effect alarm armed")
    }
}
