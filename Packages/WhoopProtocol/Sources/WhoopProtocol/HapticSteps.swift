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

    /// Pause put in front of a repeating row. Field test 2026-12-17 (fw 50.43.2.0): on repeats the motor chip
    /// swallowed the row's first step (x3 of "1, 300 ms, 1, 300 ms, 1, 47" ran 3.4 s, not 4.3 s, and felt like
    /// "1, 47"); with a leading pause every round played in full.
    public static let loopLeadInMs = minPauseMs
    /// Pause closing each round of a repeating row. Field test 2026-12-17: with only the lead-in the rounds ran
    /// together and x3 still came out short (3.2 s, not 3.9 s); a trailing pause came closest to full length.
    /// The owner chose a clear 300 ms gap between rounds.
    public static let loopGapMs = 300

    /// `steps` made safe to repeat: a `loopGapMs` pause at the end (unless it already ends with a pause), then the
    /// lead-in pause in front (unless it starts with one), each only while a slot is free; the gap goes first.
    /// Decided on the steps that will actually encode (an out-of-range effect is dropped by `bytes(for:)`).
    public static func loopSafe(_ steps: [HapticStep]) -> [HapticStep] {
        var used = Array(steps.prefix(slotCount).filter(encodes))
        guard let first = used.first, let last = used.last else { return used }
        if used.count < slotCount, !isPause(last) { used.append(.pause(ms: loopGapMs)) }
        if used.count < slotCount, !isPause(first) { used.insert(.pause(ms: loopLeadInMs), at: 0) }
        return used
    }

    private static func isPause(_ step: HapticStep) -> Bool {
        if case .pause = step { return true }
        return false
    }

    private static func encodes(_ step: HapticStep) -> Bool {
        guard case .effect(let value) = step else { return true }
        return effectRange.contains(value) && value != excludedLongBuzzEffect
    }

    /// True when `steps` would send nothing (every byte empty), so the UI can disable Play / Arm.
    public static func isEmpty(_ steps: [HapticStep]) -> Bool {
        bytes(for: steps).allSatisfy { $0 == emptyByte }
    }
}

extension MaverickHaptics {
    /// A short single buzz: the canonical buzz effect (47) without its 240 ms trailing pause (152). The
    /// full pair took 0.64-1.0 s on a 5.0, so a cue 1 s later was sometimes rejected while it still played
    /// (workout rest countdown, 2026-12-18 log); this one ends well inside the 1 s gap.
    public static let shortBuzzSteps: [HapticStep] = [.effect(47)]

    /// RUN_HAPTIC_PATTERN_MAVERICK, the 5/MG haptic command number (19).
    public static let runHapticPatternCommand: UInt8 = 0x13

    /// 12-byte live body for a custom row: `[0x01] + 8 waveform bytes + [loopControl 0, 0] + [overallLoop]`.
    /// overallLoop = plays - 1, with plays clamped to 1...`customBuzzMaxPlays`, so out-of-range input never
    /// reaches the wire (overallLoop 7 wedged the motor on a 5.0 until reboot, 2026-12-16).
    public static func customBuzz(steps: [HapticStep], plays: Int = 1) -> [UInt8] {
        [customBuzzRevision] + HapticStepEncoder.bytes(for: playedSteps(steps, plays: plays)) + noLoopControl
            + [noRepeatsOverallLoop + UInt8(clampedPlays(plays) - 1)]
    }

    /// The steps actually written: a repeating row gets the loop gap and lead-in (see `HapticStepEncoder.loopSafe`).
    /// The app logs these so the log matches the wire.
    public static func playedSteps(_ steps: [HapticStep], plays: Int) -> [HapticStep] {
        clampedPlays(plays) > 1 ? HapticStepEncoder.loopSafe(steps) : steps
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
    /// A looping row gets the loop gap and lead-in (see `HapticStepEncoder.loopSafe`).
    public static func custom(steps: [HapticStep], loops: Bool = false) -> AlarmHapticPattern {
        let written = loops ? HapticStepEncoder.loopSafe(steps) : steps
        return AlarmHapticPattern(name: "custom \(HapticStepEncoder.describe(written))",
                                  effects: HapticStepEncoder.bytes(for: written), repeats: loops ? alarmLoopRepeats : 0)
    }
}
