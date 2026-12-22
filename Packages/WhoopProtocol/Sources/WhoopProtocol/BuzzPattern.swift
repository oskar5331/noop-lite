import Foundation

/// A candidate message pattern for the 5/MG motor: a row of steps and how often it plays. Used only by
/// Strap test → Buzz patterns until the owner has picked the final set on a real strap.
public struct BuzzPattern: Equatable, Identifiable, Sendable {
    /// What the buzz tells the wearer; variations of one message share it.
    public enum Message: String, CaseIterable, Sendable {
        case simple = "Simple buzz"
        case checkPhone = "Check phone"
        case pleaseConfirm = "Please confirm"
        case confirmed = "Confirmed"
        case rejected = "Rejected"
        case move = "Move"
        case error = "Error"
    }

    public let message: Message
    /// Empty for the suggested pattern of a message, else what differs ("faster").
    public let variation: String
    /// How it should feel, in words.
    public let feel: String
    public let steps: [HapticStep]
    public let plays: Int

    public var name: String { variation.isEmpty ? message.rawValue : "\(message.rawValue), \(variation)" }
    public var id: String { name }

    init(_ message: Message, variation: String = "", feel: String, steps: [HapticStep], plays: Int = 1) {
        self.message = message
        self.variation = variation
        self.feel = feel
        self.steps = steps
        self.plays = plays
    }

    /// Longest one buzz took on a 5.0 (a buzz plus its 240 ms pause took up to 1.0 s); shorter effects end sooner.
    static let longestEffectMs = 760
    /// Room for the Bluetooth write before the buzz starts.
    static let startMarginMs = 500

    /// Longest this pattern can still be buzzing after it is sent. The strap ignores a new pattern until then.
    public var longestPlaySeconds: Double {
        let rowMs = MaverickHaptics.playedSteps(steps, plays: plays).reduce(0) { total, step in
            switch step {
            case .effect: return total + Self.longestEffectMs
            case .pause(let ms): return total + ms
            }
        }
        return Double(rowMs * MaverickHaptics.clampedPlays(plays) + Self.startMarginMs) / 1000
    }

    // DRV library effects (names from the driver family's list; how they feel on a 5.0 is what the page tests).
    private static let strongClick = HapticStep.effect(1)
    private static let tripleClick = HapticStep.effect(12)
    private static let strongBuzz = HapticStep.effect(14)
    private static let buzz = HapticStep.effect(47)
    /// Buzzes with no pause between them felt like one long buzz (alarm pattern test, 2026-12-17).
    private static let longBuzz = [buzz, buzz, buzz]

    /// Clear gap between two parts of one message; the pause the proven alarm body carries.
    static let partGapMs = 240
    /// Quick repeats: short enough to feel like one burst.
    static let quickGapMs = 140
    static let fasterGapMs = 80
    static let slowerGapMs = 200
    /// Two clicks felt as one double tap.
    static let clickGapMs = 100
    /// Splits the footsteps into two pairs.
    static let stepPairGapMs = 640
    /// Six buzzes are three played twice: seven don't fit the 8-step row, and more than 5 plays is not safe.
    static let errorPlays = 2

    /// The suggested pattern per message, in `Message` order. The blind test uses these.
    public static let suggested: [BuzzPattern] = [
        BuzzPattern(.simple, feel: "One regular buzz", steps: [buzz]),
        BuzzPattern(.checkPhone, feel: "One long, one short", steps: longBuzz + [.pause(ms: partGapMs), buzz]),
        BuzzPattern(.pleaseConfirm, feel: "One long, two short",
                    steps: longBuzz + [.pause(ms: partGapMs), buzz, .pause(ms: partGapMs), buzz]),
        BuzzPattern(.confirmed, feel: "Two quick taps", steps: [strongClick, .pause(ms: clickGapMs), strongClick]),
        BuzzPattern(.rejected, feel: "Two long", steps: longBuzz + [.pause(ms: partGapMs)] + longBuzz),
        BuzzPattern(.move, feel: "Footsteps, two pairs",
                    steps: [buzz, .pause(ms: partGapMs), buzz, .pause(ms: stepPairGapMs),
                            buzz, .pause(ms: partGapMs), buzz]),
        BuzzPattern(.error, feel: "Six quick buzzes", steps: threeQuick(buzz, gapMs: quickGapMs), plays: errorPlays)
    ]

    /// Alternatives to compare with the suggested Error and Confirmed.
    public static let variations: [BuzzPattern] = [
        BuzzPattern(.error, variation: "faster", feel: "Six buzzes, shorter pauses",
                    steps: threeQuick(buzz, gapMs: fasterGapMs), plays: errorPlays),
        BuzzPattern(.error, variation: "slower", feel: "Six buzzes, longer pauses",
                    steps: threeQuick(buzz, gapMs: slowerGapMs), plays: errorPlays),
        BuzzPattern(.error, variation: "strong", feel: "Six strong buzzes",
                    steps: threeQuick(strongBuzz, gapMs: quickGapMs), plays: errorPlays),
        BuzzPattern(.error, variation: "clicks", feel: "Seven quick clicks",
                    steps: [tripleClick, .pause(ms: clickGapMs), tripleClick, .pause(ms: clickGapMs), strongClick]),
        BuzzPattern(.confirmed, variation: "buzzes", feel: "Two quick regular buzzes",
                    steps: [buzz, .pause(ms: quickGapMs), buzz])
    ]

    /// Ends with a pause, so a repeated round keeps the same rhythm and needs no extra loop gap.
    private static func threeQuick(_ effect: HapticStep, gapMs: Int) -> [HapticStep] {
        [effect, .pause(ms: gapMs), effect, .pause(ms: gapMs), effect, .pause(ms: gapMs)]
    }
}
