import SwiftUI
import WhoopProtocol

/// Strap test → Effects. Edit a row of up to 8 steps, play it, or arm it as a 2-minute alarm.
struct EffectExplorerSection: View {
    @EnvironmentObject private var model: AppModel
    @State private var steps: [HapticStep] = [.effect(plainBuzzEffect)]
    @State private var confirmArm = false
    @State private var plays = 1
    @State private var loopAlarm = true

    /// The plain buzz, the only effect used so far.
    private static let plainBuzzEffect: UInt8 = 47
    /// The pause the proven alarm body carries after its buzz (byte 152), as a familiar starting point.
    private static let defaultPauseMs = 240
    /// Stepper moves pauses in 100 ms steps; finer steps are too slow to dial with + / -.
    private static let pauseStepUnits = 10
    private static let pauseStepMs = HapticStepEncoder.pauseUnitMs * pauseStepUnits
    /// DRV library "strong buzz" and "strong click" (hypothesis): contrast with the plain buzz.
    private static let strongBuzzEffect: UInt8 = 14
    private static let strongClickEffect: UInt8 = 1
    /// Gap long enough to feel clicks as separate taps.
    private static let clickGapMs = 300
    /// Play repeat range; the cap is the most plays proven safe on a 5.0.
    private static let playsRange = 1...MaverickHaptics.customBuzzMaxPlays

    private static let presets: [(label: String, steps: [HapticStep])] = [
        ("Buzz", [.effect(plainBuzzEffect)]),
        ("Buzz, pause, buzz", [.effect(plainBuzzEffect), .pause(ms: defaultPauseMs), .effect(plainBuzzEffect)]),
        ("Strong buzz", [.effect(strongBuzzEffect)]),
        ("Three clicks", [.effect(strongClickEffect), .pause(ms: clickGapMs), .effect(strongClickEffect),
                          .pause(ms: clickGapMs), .effect(strongClickEffect)])
    ]

    var body: some View {
        Section {
            ForEach(steps.indices, id: \.self) { index in
                stepRow(index)
            }
            HStack {
                Button("Add effect") { add(.effect(Self.plainBuzzEffect)) }
                Button("Add pause") { add(.pause(ms: Self.defaultPauseMs)) }
                Button("Remove last") { steps.removeLast() }.disabled(steps.isEmpty)
            }
            .buttonStyle(.bordered)
            ForEach(Self.presets, id: \.label) { preset in
                Button(preset.label) { steps = preset.steps }
            }
            Stepper("Plays \u{00D7}\(plays)", value: $plays, in: Self.playsRange)
            Button("Play") { model.probeEffectPlay(steps, plays: plays) }
                .disabled(HapticStepEncoder.isEmpty(steps))
            Toggle("Alarm loops 30 s", isOn: $loopAlarm)
            Button("Arm as alarm in \(StrapProbe.testAlarmLeadMinutes) min") { confirmArm = true }
                .disabled(HapticStepEncoder.isEmpty(steps))
                .confirmationDialog("Replace the alarm on the strap?", isPresented: $confirmArm,
                                    titleVisibility: .visible) {
                    Button("Arm effect alarm") { model.probeEffectArmAsAlarm(steps, loops: loopAlarm) }
                } message: {
                    Text("This replaces your strap alarms until the test ends. Undo: End test in Alarm slots.")
                }
        } header: {
            Text("Effects")
        }
    }

    /// The stepper jumps over the excluded long-buzz effect in the direction it was moving.
    private static func skippingExcluded(_ new: UInt8, from old: UInt8) -> UInt8 {
        guard new == HapticStepEncoder.excludedLongBuzzEffect else { return new }
        return new > old ? new + 1 : new - 1
    }

    private func add(_ step: HapticStep) {
        if steps.count < HapticStepEncoder.slotCount { steps.append(step) }
    }

    @ViewBuilder
    private func stepRow(_ index: Int) -> some View {
        switch steps[index] {
        case .effect(let value):
            Stepper("Effect \(value)", value: Binding(
                get: { Int(value) },
                set: { steps[index] = .effect(Self.skippingExcluded(UInt8(clamping: $0), from: value)) }
            ), in: Int(HapticStepEncoder.effectRange.lowerBound)...Int(HapticStepEncoder.effectRange.upperBound))
        case .pause(let ms):
            Stepper("Pause \(ms) ms", value: Binding(
                get: { ms },
                set: { steps[index] = .pause(ms: $0) }
            ), in: HapticStepEncoder.minPauseMs...HapticStepEncoder.maxPauseMs, step: Self.pauseStepMs)
        }
    }
}
