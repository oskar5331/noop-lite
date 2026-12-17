import Foundation

/// One step of a custom 5/MG haptic row: a library effect or a pause. The strap's haptic body carries
/// 8 waveform bytes for a DRV2625-class motor driver. Hypothesis under test (Strap test → Effects):
/// 1...123 are library effects (47 is the plain buzz), bytes >= 128 are pauses of (n - 128) * 10 ms.
public enum HapticStep: Equatable, Sendable {
    case effect(UInt8)
    case pause(ms: Int)
}

/// Encodes steps to waveform bytes and owns the caps. Pure, so the caps are testable without a strap.
public enum HapticStepEncoder {
    /// Library effects admitted, minus `excludedLongBuzzEffect`. The alarm encoder accepts the same
    /// bytes (see `allowedBytes`).
    public static let effectRange: ClosedRange<UInt8> = 1...123
    /// DRV "long buzz for programmatic stopping": runs until stopped and nothing here can stop it.
    public static let excludedLongBuzzEffect: UInt8 = 118
    /// Pause bytes are `pauseBaseByte + ms / pauseUnitMs`.
    public static let pauseBaseByte: UInt8 = 128
    /// Pause resolution in milliseconds.
    public static let pauseUnitMs = 10
    /// Shortest pause written.
    public static let minPauseMs = 10
    /// Longest pause written; byte 251 is the largest value the strap's alarm validator accepts.
    public static let maxPauseMs = 1230
    /// Waveform slots in the body.
    public static let slotCount = 8
    /// Unused slot value (end of waveform).
    public static let emptyByte: UInt8 = 0

    /// Every byte the encoders may write: 0, 1...123 except 118, 129...251.
    public static let allowedBytes: Set<UInt8> = {
        var set: Set<UInt8> = [emptyByte]
        for byte in effectRange where byte != excludedLongBuzzEffect { set.insert(byte) }
        let first = pauseBaseByte + UInt8(minPauseMs / pauseUnitMs)
        let last = pauseBaseByte + UInt8(maxPauseMs / pauseUnitMs)
        for byte in first...last { set.insert(byte) }
        return set
    }()

    /// The 8 waveform bytes for `steps`: extra steps are dropped, effects outside the allowed set are
    /// skipped, pauses are rounded to 10 ms and clamped to 10...1230 ms, and the rest is padded with 0.
    public static func bytes(for steps: [HapticStep]) -> [UInt8] {
        var out: [UInt8] = []
        for step in steps.prefix(slotCount) {
            switch step {
            case .effect(let value):
                if effectRange.contains(value), value != excludedLongBuzzEffect { out.append(value) }
            case .pause(let ms):
                let clamped = min(max(ms, minPauseMs), maxPauseMs)
                let units = (clamped + pauseUnitMs / 2) / pauseUnitMs
                out.append(pauseBaseByte + UInt8(clamping: units))
            }
        }
        return out + [UInt8](repeating: emptyByte, count: slotCount - out.count)
    }

    /// Log text for what is actually SENT, such as "47, pause 240 ms, 14": built from the encoded bytes,
    /// so a skipped effect (118, out of range) or a rounded pause never shows differently in the log.
    public static func describe(_ steps: [HapticStep]) -> String {
        describe(bytes: bytes(for: steps))
    }

    /// Log text for 8 waveform bytes; empty slots are left out.
    public static func describe(bytes: [UInt8]) -> String {
        let text = bytes.filter { $0 != emptyByte }.map { byte -> String in
            byte > pauseBaseByte
                ? "pause \(Int(byte - pauseBaseByte) * pauseUnitMs) ms"
                : String(byte)
        }.joined(separator: ", ")
        return text.isEmpty ? "(empty)" : text
    }

    /// True when `steps` would send nothing (every byte empty), so the UI can disable Play / Arm.
    public static func isEmpty(_ steps: [HapticStep]) -> Bool {
        bytes(for: steps).allSatisfy { $0 == emptyByte }
    }
}

extension MaverickHaptics {
    /// RUN_HAPTIC_PATTERN_MAVERICK, the 5/MG haptic command number (19).
    public static let runHapticPatternCommand: UInt8 = 0x13

    /// 12-byte live body for a custom row: `[0x01] + 8 waveform bytes + [loopControl 0, 0] + [overallLoop]`.
    /// overallLoop = plays - 1, with plays clamped to 1...`customBuzzMaxPlays`, so out-of-range input never
    /// reaches the wire (overallLoop 7 wedged the motor on a 5.0 until reboot, 2026-12-16).
    public static func customBuzz(steps: [HapticStep], plays: Int = 1) -> [UInt8] {
        [customBuzzRevision] + HapticStepEncoder.bytes(for: steps) + noLoopControl
            + [noRepeatsOverallLoop + UInt8(clampedPlays(plays) - 1)]
    }

    /// `plays` clamped to 1...`customBuzzMaxPlays`; the app logs this so the log matches the wire.
    public static func clampedPlays(_ plays: Int) -> Int {
        min(max(plays, 1), customBuzzMaxPlays)
    }

    /// Most plays of one custom row: overallLoop 0-4 finished cleanly on a 5.0, overallLoop 7 (8 plays)
    /// wedged the motor until reboot (2026-12-16).
    public static let customBuzzMaxPlays = 5

    /// Body revision of the notification haptic (cmd 0x13).
    static let customBuzzRevision: UInt8 = 0x01
    /// loopControl u16 LE = 0: no per-effect looping.
    static let noLoopControl: [UInt8] = [0x00, 0x00]
    /// overallLoop = 0: play once; the base that plays - 1 is added to.
    public static let noRepeatsOverallLoop: UInt8 = 0
}

extension AlarmHapticPattern {
    /// Repeats for a looping custom alarm: the proven daily-alarm setting (7 with the fixed 30 s duration),
    /// which buzzes about 30 s and stops by itself; a double-tap stops it early.
    public static let alarmLoopRepeats: UInt8 = AlarmPayload.alarmMaxRepeats

    /// A custom row as an alarm pattern: no crescendo; plays once, or loops the proven 30 s when `loops`.
    public static func custom(steps: [HapticStep], loops: Bool = false) -> AlarmHapticPattern {
        AlarmHapticPattern(name: "custom \(HapticStepEncoder.describe(steps))",
                           effects: HapticStepEncoder.bytes(for: steps), repeats: loops ? alarmLoopRepeats : 0)
    }
}
