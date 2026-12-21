import SwiftUI
import WhoopProtocol

/// Strap test › Buzz › Effect lab. Edit a row of up to 8 steps, play it, or arm it as a 2-minute alarm.
struct EffectLabView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    @State private var steps: [HapticStep] = [.effect(plainBuzzEffect)]
    @State private var preset: String? = presets.first?.label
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

    /// Names for the effects the presets use; any other number is shown bare.
    private static let effectNames: [UInt8: String] = [
        plainBuzzEffect: "Normal buzz", strongBuzzEffect: "Strong buzz", strongClickEffect: "Strong click"
    ]

    private static let presets: [(label: String, steps: [HapticStep])] = [
        ("Buzz", [.effect(plainBuzzEffect)]),
        ("Buzz, pause, buzz", [.effect(plainBuzzEffect), .pause(ms: defaultPauseMs), .effect(plainBuzzEffect)]),
        ("Strong buzz", [.effect(strongBuzzEffect)]),
        ("Three clicks", [.effect(strongClickEffect), .pause(ms: clickGapMs), .effect(strongClickEffect),
                          .pause(ms: clickGapMs), .effect(strongClickEffect)])
    ]

    private var playable: Bool { !HapticStepEncoder.isEmpty(steps) && live.connected && live.encryptedBond }

    var body: some View {
        List {
            Section {
                PageIntro("Tries buzz patterns the strap may support. Numbers are the strap's built-in effects; "
                          + "\(Self.plainBuzzEffect) is the normal buzz.")
            }
            presetsSection
            stepsSection
            playSection
            alarmSection
        }
        .groupedList()
        .listSectionSpacing(.compact)
        .navigationTitle("Effect lab")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(theme.bg, for: .navigationBar)
    }

    private var presetsSection: some View {
        Section {
            FlowLayout {
                ForEach(Self.presets, id: \.label) { item in
                    Button(item.label) { steps = item.steps; preset = item.label }
                        .buttonStyle(.pill(preset == item.label ? .accent : .plain))
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        } header: { GroupHeader("Start from") }
    }

    private var stepsSection: some View {
        Section {
            ForEach(steps.indices, id: \.self) { index in
                stepRow(index)
            }
            HStack(spacing: ThemeSpace.s2) {
                Group {
                    Button("+ Effect") { add(.effect(Self.plainBuzzEffect)) }
                    Button("+ Pause") { add(.pause(ms: Self.defaultPauseMs)) }
                }
                .buttonStyle(.pill(.plain, fill: true))
                .disabled(steps.count >= HapticStepEncoder.slotCount)
                Button("Remove") { steps.removeLast(); preset = nil }.buttonStyle(.pill(.danger, fill: true))
                    .disabled(steps.isEmpty)
            }
        } header: { GroupHeader("Steps (\(steps.count) of \(HapticStepEncoder.slotCount))") }
        .groupedRows()
    }

    private var playSection: some View {
        Section {
            DetailRow("Repeat ×\(plays)", detail: "Up to \(Self.playsRange.upperBound) rounds.") {
                plusMinus(minus: { plays = max(plays - 1, Self.playsRange.lowerBound) },
                          plus: { plays = min(plays + 1, Self.playsRange.upperBound) }, label: "repeat")
            }
            DetailRow("Play on strap", detail: "Buzzes now. Nothing is stored.") {
                Button("Play") { model.probeEffectPlay(steps, plays: plays) }.buttonStyle(.pill(.accent))
                    .disabled(!playable)
            }
        } header: { GroupHeader("Play") }
        .groupedRows()
    }

    private var alarmSection: some View {
        Section {
            DetailToggle(title: "Loop for 30 s", detail: "Off: plays once, like Play.", isOn: $loopAlarm)
            DetailRow("Ring in \(StrapProbe.testAlarmLeadMinutes) min",
                      detail: "Takes your alarms off the strap. Restore from the banner.") {
                Button("Arm") { confirmArm = true }.buttonStyle(.pill)
                    .disabled(!playable)
            }
            .confirmationDialog("Replace the alarm on the strap?", isPresented: $confirmArm,
                                titleVisibility: .visible) {
                Button("Arm effect alarm") { model.probeEffectArmAsAlarm(steps, loops: loopAlarm) }
            } message: {
                Text("This takes your alarms off the strap until the test ends. Undo: Restore on the Strap test "
                     + "or Alarms banner.")
            }
        } header: { GroupHeader("As an alarm") }
        .groupedRows()
    }

    /// The stepper jumps over the excluded long-buzz effect in the direction it was moving.
    private static func skippingExcluded(_ new: UInt8, from old: UInt8) -> UInt8 {
        guard new == HapticStepEncoder.excludedLongBuzzEffect else { return new }
        return new > old ? new + 1 : new - 1
    }

    private func add(_ step: HapticStep) {
        if steps.count < HapticStepEncoder.slotCount { steps.append(step); preset = nil }
    }

    private func plusMinus(minus: @escaping () -> Void, plus: @escaping () -> Void, label: String) -> some View {
        HStack(spacing: ThemeSpace.s2) {
            Button("−", action: minus).buttonStyle(.pill).accessibilityLabel("Less \(label)")
            Button("+", action: plus).buttonStyle(.pill).accessibilityLabel("More \(label)")
        }
    }

    @ViewBuilder
    private func stepRow(_ index: Int) -> some View {
        switch steps[index] {
        case .effect(let value):
            let range = HapticStepEncoder.effectRange
            DetailRow("\(index + 1) · Effect \(value)", detail: Self.effectNames[value]) {
                plusMinus(minus: { setEffect(index, from: value, to: value > range.lowerBound ? value - 1 : value) },
                          plus: { setEffect(index, from: value, to: value < range.upperBound ? value + 1 : value) },
                          label: "effect \(index + 1)")
            }
        case .pause(let ms):
            DetailRow("\(index + 1) · Pause \(ms) ms") {
                plusMinus(minus: { setPause(index, ms - Self.pauseStepMs) },
                          plus: { setPause(index, ms + Self.pauseStepMs) }, label: "pause \(index + 1)")
            }
        }
    }

    private func setEffect(_ index: Int, from old: UInt8, to new: UInt8) {
        let next = Self.skippingExcluded(new, from: old)
        guard HapticStepEncoder.effectRange.contains(next) else { return }
        steps[index] = .effect(next)
        preset = nil
    }

    private func setPause(_ index: Int, _ ms: Int) {
        steps[index] = .pause(ms: min(max(ms, HapticStepEncoder.minPauseMs), HapticStepEncoder.maxPauseMs))
        preset = nil
    }
}
