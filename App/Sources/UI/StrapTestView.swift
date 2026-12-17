import SwiftUI
import UIKit

/// Settings → Experiments → Strap test, on the design canvas's Strap test board: Checks, Tools,
/// Live events, Copy report. See `StrapProbe` for what it may send; this screen only lays out the
/// same probe actions (buzz cap, reboot and test-alarm confirmations unchanged).
struct StrapTestView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    @State private var confirmReboot = false
    @State private var confirmTestAlarm = false
    @State private var copied = false

    private var ready: Bool { live.connected && live.encryptedBond }

    var body: some View {
        List {
            checksSection
            alarmSection
            AlarmSlotTestSection().disabled(!ready)
            EffectExplorerSection().disabled(!ready)
            DoubleTapTestSection(test: model.doubleTapTest)
            toolsSection
            eventsSection
        }
        .groupedList()
        .safeAreaInset(edge: .bottom) { copyReport }
        .navigationTitle("Strap test")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(theme.bg, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { NoticeBadge(text: "Experiment") }
        }
    }

    // MARK: Checks

    private var checksSection: some View {
        Section {
            CheckRow(title: "Status", detail: live.lastEvent.map { "Last event: \($0)" } ?? "No strap event yet") {
                ResultChip(kind: ready ? .pass : .waiting, text: live.connectionStatusLabel)
            }
            CheckRow(title: "Double-tap",
                     detail: model.doubleTapCount > 0 ? "\(model.doubleTapCount) this run" : "Tap the strap twice") {
                ResultChip(kind: model.doubleTapCount > 0 ? .pass : .waiting,
                           text: model.doubleTapCount > 0 ? "Seen" : "Waiting")
            }
            CheckRow(title: "Buzz", detail: "Still buzzing? Double-tap the strap or reboot it.") {
                EmptyView()
            }
            buzzChoices
            CheckRow(title: "Alarm in \(StrapProbe.testAlarmLeadMinutes) minutes",
                     detail: "Replaces your daily alarm until you restore it") {
                RunButton(label: "Set test alarm") { confirmTestAlarm = true }
                    .disabled(!ready)
            }
            .confirmationDialog("Replace the alarm on the strap?", isPresented: $confirmTestAlarm,
                                titleVisibility: .visible) {
                Button("Set test alarm") { model.probeAlarmSoon() }
            } message: {
                Text("The test alarm replaces your daily alarm until you tap Restore.")
            }
        } header: {
            GroupHeader("Checks")
        }
        .groupedRows()
    }

    private var buzzChoices: some View {
        HStack(spacing: ThemeSpace.s2) {
            ForEach(StrapProbe.buzzChoices, id: \.self) { n in
                Button("×\(n)") { model.probeBuzz(loops: n) }
                    .buttonStyle(.secondary)
                    .accessibilityLabel("Buzz \(n) times")
            }
        }
    }

    // MARK: Alarm

    private var alarmSection: some View {
        Section {
            ActionRow(title: "Read back stored alarm") { model.probeReadAlarm() }
            ActionRow(title: "Disarm alarm") { model.probeDisarm() }
            ActionRow(title: "Restore my daily alarm") { model.probeRestoreDailyAlarm() }
        } header: {
            GroupHeader("Alarm")
        } footer: {
            GroupFooter("Tap Restore when done.")
        }
        .disabled(!ready)
        .groupedRows()
    }

    // MARK: Tools

    private var toolsSection: some View {
        Section {
            NavigationLink {
                DebugToolsView()
            } label: {
                Text("Debug log")
            }
            ActionRow(title: "Reboot strap") { confirmReboot = true }
                .disabled(!live.connected)
                .confirmationDialog("Reboot the strap?", isPresented: $confirmReboot, titleVisibility: .visible) {
                    Button("Reboot", role: .destructive) { model.probeReboot() }
                } message: {
                    Text("The strap restarts and reconnects by itself. Stored data on the strap is kept.")
                }
            ActionRow(title: "Show test card now") { model.probeShowTestCard() }
            ActionRow(title: "End test cards") { model.probeEndTestCards() }
        } header: {
            GroupHeader("Tools")
        } footer: {
            GroupFooter("Reboot stops a buzz that won't end. The test card is a Lock Screen countdown; "
                        + "the Shortcuts action \"Show test card\" starts the same one.")
        }
        .groupedRows()
    }

    // MARK: Live events

    private var eventsSection: some View {
        Section {
            EventLog(lines: Array(live.log.suffix(StrapTestView.eventLines).reversed()))
                .listRowInsets(EdgeInsets())
                .listRowBackground(theme.codeBg)
        } header: {
            GroupHeader("Live events")
        }
    }

    /// Newest strap log lines shown under Live events.
    static let eventLines = 40

    private var copyReport: some View {
        Button {
            UIPasteboard.general.string = model.debugLogger?.clipboardText() ?? live.exportableLogText()
            copied = true
        } label: {
            Label(copied ? "Copied" : "Copy report", systemImage: "doc.on.doc")
        }
        .buttonStyle(.secondary)
        .padding(.horizontal, ThemeSpace.s4)
        .padding(.vertical, ThemeSpace.s2)
        .background(theme.bg)
    }
}

/// A check: title (body ink) over a detail line (footnote ink-muted), with a trailing chip or button.
private struct CheckRow<Trailing: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    let detail: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: ThemeSpace.s3) {
            VStack(alignment: .leading, spacing: ThemeSpace.s1 / 2) {
                Text(title).textStyle(ThemeType.body).foregroundStyle(theme.ink)
                Text(detail).textStyle(ThemeType.footnote.regular).foregroundStyle(theme.inkMuted)
            }
            Spacer(minLength: ThemeSpace.s2)
            trailing
        }
        .frame(minHeight: ComponentMetrics.checkRowHeight)
    }
}

/// Round 44 pt run button on surface-2 (play glyph in ink).
private struct RunButton: View {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "play.fill")
                .font(.system(size: ComponentMetrics.chipGlyph + ThemeSpace.s1))
                .foregroundStyle(theme.ink)
                .frame(width: ThemeSize.touchMin, height: ThemeSize.touchMin)
                .background(theme.surface2, in: Circle())
                .opacity(isEnabled ? 1 : ComponentMetrics.disabledOpacity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
