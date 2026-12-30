import Foundation
import WhoopProtocol

/// Charger, battery and battery pack events. Split out of `FrameRouter.handle` because they arrive on two
/// routes: straight from the strap, and through a sync. Only the first route used to move the charging status,
/// and a sync on a strap that sends no history hardly ever ends (field log 2026-12-30: 04:09 to 04:29, then the
/// next one at once), so putting the strap on its charger showed nothing.
extension FrameRouter {
    /// `ev` is "NAME(rawValue)". The caller has checked that the frame is intact and not replayed history.
    func handlePowerEvent(_ ev: String, parsed: ParsedFrame, frame: [UInt8]) {
        let at = parsed.parsed["event_timestamp"]?.intValue ?? state.lastPowerEventAt
        // A replay is at most the live window old; a bigger step back is the strap's clock being set right.
        let behindSeconds = state.lastPowerEventAt - at
        guard Self.isPowerEvent(ev, frame),
              behindSeconds <= 0 || behindSeconds > Self.liveGestureWindowSeconds else { return }
        state.lastPowerEventAt = at
        if ev.hasPrefix("BATTERY_LEVEL") {
            // The strap's own gauge, about every 8 minutes: the authority on whether it is charging.
            if let ch = parsed.parsed["battery_charging"]?.intValue { setCharging(ch != 0, source: ev) }
            if let mv = parsed.parsed["battery_mV"]?.intValue { state.batteryMv = mv }
            if let pct = parsed.parsed["battery_pct"]?.doubleValue { state.setBattery(pct) }
        } else if ev.hasPrefix("CHARGING_ON") || ev.hasPrefix("BATTERY_PACK_CONNECTED") {
            // Raised the moment the pack goes on, so the bolt does not wait for the gauge (upstream #1826).
            setCharging(true, source: ev)
        } else if ev.hasPrefix("CHARGING_OFF") || ev.hasPrefix("BATTERY_PACK_REMOVED") {
            setCharging(false, source: ev)
            // A detached pack must not leave its last charge on screen.
            if ev.hasPrefix("BATTERY_PACK_REMOVED") { state.packSocPct = nil }
        }
        handlePackInfo(frame)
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

    /// The pack's own events, relayed while it is attached. After a reconnect the edge events are long gone and
    /// the gauge can take minutes, so an attached pack answers "charging?" only while nothing else has.
    func handlePackRelay(_ frame: [UInt8], now: Int = Int(Date().timeIntervalSince1970)) {
        guard let event = PackRelayEvent.decode(frame),
              abs(now - event.timestamp) <= FrameRouter.liveGestureWindowSeconds else { return }
        if state.charging == nil { setCharging(true, source: "battery pack message") }
        // The charge field's place is not confirmed on this strap, so it is logged to compare with event 109.
        if event.number == PackRelayEvent.chargeReport, state.lastPackRelayPayload != event.payload {
            state.lastPackRelayPayload = event.payload
            state.append(log: AppModel.stamped("Pack: charge report "
                + event.payload.map { String(format: "%02x", $0) }.joined()))
        }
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
