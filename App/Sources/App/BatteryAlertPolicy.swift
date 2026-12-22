import Foundation

/// Copied from upstream `Strand/System/BatteryNotifier.swift` (`BatteryNotifier.BatteryAlertPolicy`, 2a1de76),
/// unchanged apart from being a top-level type. Thresholds and hysteresis are upstream #368 / #80 / #514.
enum BatteryAlertPolicy {
    static let lowThreshold = 15
    static let lowRearmAbove = 25
    static let fullThreshold = 100

    /// `charging == nil` means unknown — the low alert still fires (only a confirmed `true`
    /// suppresses it). Returns the fire decisions plus the next persisted flag state.
    ///
    /// `clearFull` (#514): the strap was showing a "fully charged" notification and has now
    /// dropped below 100% — the standing note is stale, so cancel it. It's exactly the full
    /// re-arm transition (previouslyFullAlerted && pct < fullThreshold), surfaced so the
    /// notifier can pull the delivered + pending full-charge notification by its id.
    static func evaluate(pct: Int,
                         charging: Bool?,
                         lowAlerted: Bool,
                         fullAlerted: Bool)
        -> (fireLow: Bool, fireFull: Bool, clearFull: Bool, newLowAlerted: Bool, newFullAlerted: Bool) {
        var low = lowAlerted
        var full = fullAlerted
        // The stale 100%-full note must be cleared the moment we re-arm below the full line.
        let clearFull = fullAlerted && pct < fullThreshold
        // Re-arm (hysteresis) so jitter near a threshold can't re-fire. #80: re-arm ONLY on genuine
        // recovery (pct >= lowRearmAbove), NOT on charging. The strap reports its charge bit only every
        // ~8 min, so it flickers true→nil; re-arming on `true` then firing on the `nil` gap re-fired the
        // low alert repeatedly WHILE charging. `fireLow`'s `charging != true` still suppresses an explicit
        // charging reading, and a null-charging strap (generic/FTMS) still alerts.
        if pct >= lowRearmAbove { low = false }
        if pct < fullThreshold { full = false }
        // Fire at most once per genuine crossing.
        let fireLow = !low && pct <= lowThreshold && charging != true
        let fireFull = !full && pct >= fullThreshold
        if fireLow { low = true }
        if fireFull { full = true }
        return (fireLow, fireFull, clearFull, low, full)
    }
}
