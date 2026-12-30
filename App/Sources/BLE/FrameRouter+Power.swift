import Foundation
import WhoopProtocol

/// Charger, battery and battery pack events. Split out of `FrameRouter.handle` because they arrive on two
/// routes: straight from the strap, and through a sync. Only the first route used to move the charging status,
/// and a sync on a strap that sends no history hardly ever ends (field log 2026-12-30: 04:09 to 04:29, then the
/// next one at once), so putting the strap on its charger showed nothing.
extension FrameRouter {
    /// `ev` is "NAME(rawValue)". The caller has checked that the frame is intact and not replayed history.
    func handlePowerEvent(_ ev: String, parsed: ParsedFrame, frame: [UInt8], now: Date = Date()) {
        let at = parsed.parsed["event_timestamp"]?.intValue ?? state.lastPowerEventAt
        // A replay is at most the live window old; a bigger step back is the strap's clock being set right.
        let behindSeconds = state.lastPowerEventAt - at
        guard Self.isPowerEvent(ev, frame),
              behindSeconds <= 0 || behindSeconds > Self.liveGestureWindowSeconds else { return }
        state.lastPowerEventAt = at
        if ev.hasPrefix("BATTERY_LEVEL") {
            if let ch = parsed.parsed["battery_charging"]?.intValue { handleGauge(ch != 0, ev, frame, now: now) }
            if let mv = parsed.parsed["battery_mV"]?.intValue { state.batteryMv = mv }
            if let pct = parsed.parsed["battery_pct"]?.doubleValue { state.setBattery(pct) }
        } else if ev.hasPrefix("CHARGING_ON") || ev.hasPrefix("BATTERY_PACK_CONNECTED") {
            // Raised the moment the pack goes on, so the bolt does not wait for the gauge (upstream #1826).
            state.packWatch.began(at: now)
            setCharging(true, source: ev)
        } else if ev.hasPrefix("CHARGING_OFF") || ev.hasPrefix("BATTERY_PACK_REMOVED") {
            setCharging(false, source: ev)
            if ev.hasPrefix("BATTERY_PACK_REMOVED") {
                state.packWatch.removed(at: now)
                // A detached pack must not leave its last charge on screen.
                state.packSocPct = nil
            } else {
                state.packWatch.stopped(at: now)
            }
        }
        handlePackInfo(frame)
    }

    /// The strap's own gauge has the last word, except a "no" while the pack is seen charging it.
    private func handleGauge(_ on: Bool, _ ev: String, _ frame: [UInt8], now: Date) {
        if !on, state.packWatch.isCharging(now: now) {
            guard !state.gaugeDisputeLogged else { return }
            state.gaugeDisputeLogged = true
            // The whole event, once per connection: its charging bit may sit elsewhere on this firmware.
            state.append(log: AppModel.stamped("Charger: \(ev) says no while the pack is charging; ignored, frame="
                + frame.map { String(format: "%02x", $0) }.joined()))
        } else {
            setCharging(on, source: ev)
        }
    }

    private static func isPowerEvent(_ ev: String, _ frame: [UInt8]) -> Bool {
        ["BATTERY_", "CHARGING_"].contains { ev.hasPrefix($0) }
            || (frame.count > 10 && Int(frame[10]) == BatteryPackInfo.packInfoEvent)
    }

    /// The pack's charge from event 109, matched on the event byte so a schema name added later can't break it.
    /// `displayable` rejects a moved offset. Presence is not proof of charging, so it leaves the flag alone (upstream #1935).
    private func handlePackInfo(_ frame: [UInt8]) {
        guard family == .whoop5, frame.count > 10, Int(frame[10]) == BatteryPackInfo.packInfoEvent,
              let info = BatteryPackInfo.decodeEventFrame(frame) else { return }
        if info.displayable, let soc = info.socPct {
            state.packSocPct = soc
            state.append(log: AppModel.stamped("Pack: soc=\(String(format: "%.1f", soc))%"))
        } else if !info.present {
            state.packSocPct = nil
        }
    }

    /// The pack's own events, relayed every 10 to 20 s while it is attached.
    func handlePackRelay(_ frame: [UInt8], now: Date = Date()) {
        guard let event = PackRelayEvent.decode(frame),
              abs(Int(now.timeIntervalSince1970) - event.timestamp) <= FrameRouter.liveGestureWindowSeconds,
              state.packWatch.heard(chargePct: event.chargePct, at: now) else { return }
        if let pct = event.chargePct {
            // One line per whole percent, about one a minute.
            if state.packSocPct.map({ Int($0) != Int(pct) }) ?? true {
                state.append(log: AppModel.stamped("Pack: soc=\(String(format: "%.1f", pct))% (its own report)"))
            }
            state.packSocPct = pct
        }
        if state.charging != true, state.packWatch.isCharging(now: now) {
            setCharging(true, source: "battery pack message")
        }
        checkPackSilence(after: PackChargeWatch.silenceSeconds, heardAt: now)
    }

    func checkPackSilence(after seconds: TimeInterval, heardAt: Date) {
        let due = Date().addingTimeInterval(seconds)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.state.packWatch.heardAt == heardAt else { return }
            // Fired late: iOS had the app asleep, and messages from that time may still be waiting.
            if Date().timeIntervalSince(due) > Self.lateTimerSeconds {
                self.checkPackSilence(after: Self.wakeGraceSeconds, heardAt: heardAt)
            } else {
                self.packFellSilent()
            }
        }
    }

    private static let lateTimerSeconds: TimeInterval = 5
    private static let wakeGraceSeconds: TimeInterval = 20

    /// The pack is gone although no removal event came.
    func packFellSilent() {
        state.packWatch = PackChargeWatch()
        state.packSocPct = nil
        if state.charging == true { setCharging(false, source: "no battery pack message") }
    }

    /// Edges are always logged; the gauge and the pack repeat, so they get a line only when the answer changes.
    private func setCharging(_ on: Bool, source: String) {
        let changes = state.charging != on
        if changes || !source.hasPrefix("BATTERY_LEVEL") {
            state.append(log: AppModel.stamped("Charger: \(source), charging=\(on ? "yes" : "no")"))
        }
        if changes { state.charging = on }
    }
}
