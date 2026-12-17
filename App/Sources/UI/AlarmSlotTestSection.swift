import SwiftUI

/// Strap test → Alarm slots. Four opt-in tests of the strap's alarm slots; see `AlarmSlotTestPlan`.
struct AlarmSlotTestSection: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @State private var pending: AlarmSlotTestKind?

    private var activeUntil: Date? {
        AlarmSlotTestPlan.isActive(until: model.slotTestActiveUntil, now: Date()) ? model.slotTestActiveUntil : nil
    }

    private static let titles: [AlarmSlotTestKind: String] = [
        .sixSlots: "Six slots", .collision: "Same-second collision",
        .patterns: "Four patterns", .phoneAway: "Phone away"
    ]

    private static let hints: [AlarmSlotTestKind: String] = [
        .sixSlots: "Slots 1 to 6 fire a minute apart.",
        .collision: "Slots 2 and 3 share a second, slot 4 follows 3 s later.",
        .patterns: "Slots 2 to 5 fire a minute apart, one pattern each.",
        .phoneAway: "Slot 6 fires in about 3 minutes. Then turn off Bluetooth in Control Center and wait."
    ]

    var body: some View {
        Section {
            ForEach(AlarmSlotTestKind.allCases, id: \.self) { kind in
                ActionRow(title: Self.titles[kind] ?? kind.name) { pending = kind }
            }
            if let until = activeUntil {
                ResultChip(kind: .waiting, text: "Running until \(AppModel.logTimeFormatter.string(from: until))")
            }
            ActionRow(title: "End test and restore daily alarm") { model.probeEndSlotTest() }
        } header: {
            GroupHeader("Alarm slots")
        } footer: {
            GroupFooter("Each test clears all strap alarms first, including your daily one.")
        }
        .groupedRows()
        .confirmationDialog("Clear all strap alarms?", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
            if let kind = pending {
                Button("Start \(Self.titles[kind] ?? kind.name)") { model.probeRunSlotTest(kind) }
            }
        } message: {
            Text("This clears all strap alarms, including the daily one. "
                 + (pending.flatMap { Self.hints[$0] } ?? ""))
        }
    }
}
