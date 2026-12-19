import SwiftUI
import UIKit
import DebugLog

/// Debug log › Battery test (battery test plan, 2026-12-19): Start notes both batteries, End writes
/// the summary line (hours, strap and phone drop per hour, live HR hours) and shows it to copy.
struct BatteryTestSection: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @ObservedObject var battery: BatteryMonitor
    @State private var confirmEnd = false
    @State private var copied = false

    var body: some View {
        Section {
            if let run = battery.run {
                DetailRow("Battery test running",
                          detail: "Since \(run.startedAt.formatted(date: .omitted, time: .shortened)), "
                          + "\(String(format: "%.1f", run.hours(now: Date()))) h. End after 24 h.") {
                    Button("End") { confirmEnd = true }.buttonStyle(.pill)
                }
                .confirmationDialog("End the battery test now?", isPresented: $confirmEnd, titleVisibility: .visible) {
                    Button("End and write result") { copied = false; model.endBatteryTest() }
                    Button("Cancel", role: .cancel) {}
                }
            } else {
                DetailRow("Battery test",
                          detail: "Notes phone and strap battery now. End it after 24 h for the drop per hour.") {
                    Button("Start") { model.startBatteryTest() }.buttonStyle(.pill)
                }
            }
            if let summary = battery.lastSummary {
                DetailRow("Last result", detail: summary) {
                    Button(copied ? "Copied" : "Copy") {
                        UIPasteboard.general.string = summary
                        copied = true
                    }
                    .buttonStyle(.pill)
                }
            }
        } header: { GroupHeader("Battery test") }
        .groupedRows()
    }
}
