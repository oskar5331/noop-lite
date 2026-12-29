import SwiftUI

/// Settings → Experiments → Strap test, the variant B hub: status card, a restore banner while an alarm
/// test holds the strap, Tests (one pushed page per strap capability), Tools, Live events. New tests get
/// their own page under Tests. See `StrapProbe` for what may be sent; this screen only lays out the same
/// probe actions (buzz cap, reboot and test-alarm confirmations unchanged).
struct StrapTestView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState

    var body: some View {
        List {
            Section { statusCard }
            AlarmTestBanner(onPage: false)
            testsSection
            toolsSection
            pairingSection
            eventsSection
        }
        .groupedList()
        .listSectionSpacing(.compact)
        .navigationTitle("Strap test")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(theme.bg, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { NoticeBadge(text: "Experiment") }
        }
    }

    // MARK: Status

    private var ready: Bool { live.connected && live.encryptedBond }

    private var statusCard: some View {
        HStack(spacing: ThemeSpace.s3) {
            Circle()
                .fill(ready ? theme.success : theme.warning)
                .frame(width: ComponentMetrics.statusCardDot, height: ComponentMetrics.statusCardDot)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: ThemeSpace.s1 / 2) {
                Text(live.connectionStatusLabel).textStyle(ThemeType.body.semibold).foregroundStyle(theme.ink)
                Text(live.lastEvent.map { "Last event: \($0)" } ?? "No strap event yet")
                    .textStyle(ThemeType.footnote.regular).foregroundStyle(theme.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let pct = live.batteryPct {
                Text("\(Int(pct))%").textStyle(ThemeType.footnote.regular).foregroundStyle(theme.inkMuted)
            }
        }
        .padding(.vertical, ThemeSpace.s1)
        .accessibilityElement(children: .combine)
        .listRowBackground(theme.surface)
    }

    // MARK: Tests

    private var testsSection: some View {
        Section {
            NavigationLink { BuzzTestPage() } label: {
                hubRow("Buzz", detail: "Buzz now, Effect lab")
            }
            NavigationLink { AlarmsTestPage() } label: {
                hubRow("Alarms", detail: "Test alarm, slot tests, read, disarm") {
                    if AlarmSlotTestPlan.isActive(until: model.slotTestActiveUntil, now: Date()) {
                        StateChip(text: "Running", warning: true)
                    }
                }
            }
            NavigationLink { DoubleTapTestPage() } label: {
                hubRow("Double-tap", detail: "Seen check, delay test") {
                    if model.doubleTapCount > 0 { StateChip(text: "Seen \(model.doubleTapCount)×") }
                }
            }
            NavigationLink { LockScreenTestPage() } label: {
                hubRow("Lock Screen", detail: "Test card, Shortcuts")
            }
        } header: {
            GroupHeader("Tests")
        }
        .groupedRows()
    }

    private func hubRow<Trailing: View>(_ title: String, detail: String,
                                        @ViewBuilder trailing: () -> Trailing = { EmptyView() }) -> some View {
        DetailRow(title, detail: detail, trailing: trailing)
            .frame(minHeight: ComponentMetrics.navRowHeight)
    }

    // MARK: Tools

    private var toolsSection: some View {
        Section {
            NavigationLink { DebugToolsView() } label: {
                hubRow("Debug log", detail: "Mark, notes, share with Claude")
            }
            RebootRow(detail: "Stops a buzz that won't end")
        } header: {
            GroupHeader("Tools")
        }
        .groupedRows()
    }

    // MARK: Pairing

    private var pairingSection: some View {
        Section {
            DetailRow("Simulate lost pairing", detail: "The app should pair again by itself within a minute") {
                Button("Start") { model.probeSimulateLostPairing() }
                    .buttonStyle(.pill(.plain))
                    .disabled(!ready || live.backfilling)
            }
        } header: {
            GroupHeader("Pairing")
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
}

/// "Alarm test running until 11:32 · Restore" while a test alarm, slot test or effect alarm holds the
/// strap's slots. The one Restore action on every page (the hub, Alarms, the Effect lab arm).
struct AlarmTestBanner: View {
    @EnvironmentObject private var model: AppModel
    /// On the Alarms page the banner reads "Running until…", on the hub "Alarm test running until…".
    let onPage: Bool

    var body: some View {
        if let until = model.slotTestActiveUntil,
           AlarmSlotTestPlan.isActive(until: until, now: Date()) {
            let time = AppModel.logTimeFormatter.string(from: until).prefix(Self.hourMinuteChars)
            Section {
                NoticeBanner(title: onPage ? "Running until \(time)" : "Alarm test running until \(time)",
                             detail: onPage ? "Restores by itself after that." : "Your alarms are off the strap.",
                             action: onPage ? "Restore now" : "Restore") {
                    model.probeRestoreDailyAlarm()
                }
            }
        }
    }

    /// "HH:mm" out of the log's "HH:mm:ss".
    private static let hourMinuteChars = 5
}

/// Reboot strap with its confirmation (hub Tools and Buzz › Stuck buzzing?).
struct RebootRow: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    @State private var confirm = false
    let detail: String

    var body: some View {
        DetailRow("Reboot strap", detail: detail) {
            Button("Reboot") { confirm = true }
                .buttonStyle(.pill(.danger))
                .disabled(!live.connected)
        }
        .confirmationDialog("Reboot the strap?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Reboot", role: .destructive) { model.probeReboot() }
        } message: {
            Text("The strap restarts and reconnects by itself. Stored data on the strap is kept.")
        }
    }
}
