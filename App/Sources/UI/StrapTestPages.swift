import SwiftUI

// Strap test subpages (variant B boards). Each opens with one line on what it tests and every row says
// what it does. The actions are the same `StrapProbe` calls as before; confirmations that guard strap
// alarm writes stay.

/// A pushed Strap test page: intro line, grouped sections, themed nav bar.
struct StrapTestPage<Content: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    let intro: String
    @ViewBuilder let content: Content

    var body: some View {
        List {
            Section { PageIntro(intro) }
            content
        }
        .groupedList()
        .listSectionSpacing(.compact)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(theme.bg, for: .navigationBar)
    }
}

extension LiveState {
    /// Strap writes need an encrypted link; buttons that send are disabled without one.
    var strapReady: Bool { connected && encryptedBond }
}

// MARK: - Buzz

struct BuzzTestPage: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState

    var body: some View {
        StrapTestPage(title: "Buzz", intro: "Checks that the strap buzzes the number of times the phone asks for.") {
            Section {
                VStack(alignment: .leading, spacing: ThemeSpace.s3) {
                    Text("Count the buzzes. More than \(StrapProbe.buzzChoices.max() ?? 0) is blocked: "
                         + "×8 once left the strap stuck.")
                        .textStyle(ThemeType.footnote.regular).foregroundStyle(theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: ThemeSpace.s2) {
                        ForEach(StrapProbe.buzzChoices, id: \.self) { n in
                            Button("×\(n)") { model.probeBuzz(loops: n) }
                                .buttonStyle(.pill(.plain, fill: true))
                                .accessibilityLabel("Buzz \(n) times")
                        }
                    }
                    .disabled(!live.strapReady)
                }
                .padding(.vertical, ThemeSpace.s2)
            } header: { GroupHeader("Buzz now") }
            .groupedRows()

            Section {
                NavigationLink { BuzzPatternsPage() } label: {
                    DetailRow("Buzz patterns", detail: "Play the message patterns, compare variations, take a blind test.")
                        .frame(minHeight: ComponentMetrics.navRowHeight)
                }
            } header: { GroupHeader("Message patterns") }
            .groupedRows()

            Section {
                NavigationLink { EffectLabView() } label: {
                    DetailRow("Effect lab",
                              detail: "Chain up to 8 buzz effects and pauses, play them, or ring them as an alarm.")
                        .frame(minHeight: ComponentMetrics.navRowHeight)
                }
            } header: { GroupHeader("Build your own") }
            .groupedRows()

            Section {
                RebootRow(detail: "Double-tap first. If it keeps buzzing, reboot. Data on the strap is kept.")
            } header: { GroupHeader("Stuck buzzing?") }
            .groupedRows()
        }
    }
}

// MARK: - Alarms

struct AlarmsTestPage: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    @State private var confirmTestAlarm = false
    @State private var pendingSlotTest: AlarmSlotTestKind?

    private static let titles: [AlarmSlotTestKind: String] = [
        .sixSlots: "Six slots", .collision: "Same-second collision",
        .patterns: "Four patterns", .phoneAway: "Phone away"
    ]

    private static let details: [AlarmSlotTestKind: String] = [
        .sixSlots: "Slots 1 to 6 ring a minute apart. Count the buzzes.",
        .collision: "Two slots share a second, a third rings 3 s later.",
        .patterns: "Slots 2 to 5, one buzz pattern each, a minute apart.",
        .phoneAway: "Rings in ~3 min. Turn off Bluetooth first: does the strap ring alone?"
    ]

    var body: some View {
        StrapTestPage(title: "Alarms", intro: "Checks that alarms reach the strap and wake you. Every test here "
                      + "takes your own alarms off the strap until you restore them.") {
            AlarmTestBanner(onPage: true)
            Section {
                DetailRow("Alarm in \(StrapProbe.testAlarmLeadMinutes) min",
                          detail: "One real alarm buzz, soon. Double-tap should stop it.") {
                    Button("Set") { confirmTestAlarm = true }.buttonStyle(.pill)
                }
                .confirmationDialog("Replace the alarm on the strap?", isPresented: $confirmTestAlarm,
                                    titleVisibility: .visible) {
                    Button("Set test alarm") { model.probeAlarmSoon() }
                } message: {
                    Text("The test alarm replaces your alarm list until you tap Restore.")
                }
            } header: { GroupHeader("Quick test") }
            .groupedRows()

            Section {
                ForEach(AlarmSlotTestKind.allCases, id: \.self) { kind in
                    DetailRow(Self.titles[kind] ?? kind.name, detail: Self.details[kind]) {
                        Button("Start") { pendingSlotTest = kind }.buttonStyle(.pill)
                    }
                }
            } header: { GroupHeader("Slot tests") }
            .groupedRows()
            .confirmationDialog("Clear all strap alarms?", isPresented: Binding(
                get: { pendingSlotTest != nil }, set: { if !$0 { pendingSlotTest = nil } }),
                                titleVisibility: .visible) {
                if let kind = pendingSlotTest {
                    Button("Start \(Self.titles[kind] ?? kind.name)") { model.probeRunSlotTest(kind) }
                }
            } message: {
                Text("This clears all strap alarms, including the daily one, until you restore them.")
            }

            Section {
                DetailRow("Read stored alarm", detail: "Asks the strap what it holds. Answer shows in Live events.") {
                    Button("Read") { model.probeReadAlarm() }.buttonStyle(.pill)
                }
                DetailRow("Disarm strap alarm",
                          detail: "Turns off every alarm on the strap. Restore puts your list back.") {
                    Button("Disarm") { model.probeDisarm() }.buttonStyle(.pill)
                }
            } header: {
                GroupHeader("Inspect")
            } footer: {
                GroupFooter("Effect alarms are armed from Buzz › Effect lab and use the same Restore.")
            }
            .groupedRows()
        }
        .disabled(!live.strapReady)
    }
}

// MARK: - Double-tap

struct DoubleTapTestPage: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        DoubleTapTestContent(test: model.doubleTapTest)
    }
}

/// Split out so the delay test's summary updates as taps arrive.
private struct DoubleTapTestContent: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var test: DoubleTapTest

    var body: some View {
        StrapTestPage(title: "Double-tap",
                      intro: "Checks that the phone hears a double-tap on the strap, and how fast.") {
            Section {
                DetailRow("Double-tap seen", detail: "Tap the strap twice. Counts taps since the app opened.") {
                    if model.doubleTapCount > 0 {
                        StateChip(text: "\(model.doubleTapCount) \(model.doubleTapCount == 1 ? "time" : "times")")
                    } else {
                        StateChip(text: "Waiting", warning: true)
                    }
                }
            } header: { GroupHeader("Seen check") }
            .groupedRows()

            Section {
                DetailToggle(title: "Notify on each tap",
                             detail: "Each tap posts a notification with how late the phone heard it. "
                                + "Lock the phone to test the slow path.",
                             isOn: Binding(get: { test.isOn }, set: { model.setDoubleTapTest($0) }))
                if test.summary.count > 0 {
                    DetailRow("\(test.summary.count) \(test.summary.count == 1 ? "tap" : "taps")",
                              detail: test.summary.delaysLine) {
                        Button("Reset") { model.resetDoubleTapTest() }.buttonStyle(.pill)
                    }
                }
            } header: { GroupHeader("Delay test") }
            .groupedRows()
        }
    }
}

// MARK: - Lock Screen

struct LockScreenTestPage: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        StrapTestPage(title: "Lock Screen", intro: "Checks whether a Lock Screen card can start while the app is "
                      + "closed, for a future evening alarm card.") {
            Section {
                DetailRow("Show now", detail: "A countdown card appears on the Lock Screen.") {
                    Button("Show") { model.probeShowTestCard() }.buttonStyle(.pill)
                }
                DetailRow("End all cards", detail: "Removes every test card.") {
                    Button("End") { model.probeEndTestCards() }.buttonStyle(.pill)
                }
            } header: { GroupHeader("Test card") }
            .groupedRows()

            Section {
                DetailRow("\u{201C}Show test card\u{201D} action",
                          detail: "In Shortcuts, add a time automation with this action. Then close or swipe "
                            + "away the app and see if the card still appears.")
                    .padding(.vertical, ThemeSpace.s2)
            } header: { GroupHeader("From Shortcuts") }
            .groupedRows()
        }
    }
}
