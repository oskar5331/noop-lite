import SwiftUI

/// Settings → Experiments → Strap test. See `StrapProbe` for what it may send.
struct StrapTestView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    @State private var confirmReboot = false
    @State private var confirmTestAlarm = false

    private var ready: Bool { live.connected && live.encryptedBond }

    var body: some View {
        Form {
            Section {
                LabeledContent("Status", value: live.connectionStatusLabel)
                LabeledContent("Last strap event", value: live.lastEvent ?? "none yet")
                LabeledContent("Double-taps this run", value: "\(model.doubleTapCount)")
            } footer: {
                Text("Double-tap the strap and watch the counter. If it stays at 0, the 5.0 doesn't report taps.")
            }

            DebugToolsSections()

            Section {
                HStack {
                    ForEach(StrapProbe.buzzChoices, id: \.self) { n in
                        Button("×\(n)") { model.probeBuzz(loops: n) }
                            .buttonStyle(.bordered)
                    }
                }
            } header: {
                Text("Buzz")
            } footer: {
                Text("Each sends one buzz command with that many pulses (5 at most). If the strap keeps buzzing, double-tap it or put it on the charger.")
            }

            Section {
                Button("Alarm in \(StrapProbe.testAlarmLeadMinutes) minutes") { confirmTestAlarm = true }
                    .confirmationDialog("Replace the alarm on the strap?", isPresented: $confirmTestAlarm,
                                        titleVisibility: .visible) {
                        Button("Set test alarm") { model.probeAlarmSoon() }
                    } message: {
                        Text("The test alarm replaces your daily alarm until you tap Restore.")
                    }
                Button("Read back stored alarm") { model.probeReadAlarm() }
                Button("Disarm alarm") { model.probeDisarm() }
                Button("Restore my daily alarm") { model.probeRestoreDailyAlarm() }
            } header: {
                Text("Alarm")
            } footer: {
                Text("The test alarm replaces your daily alarm on the strap. Tap Restore when done. Lock the phone and wait: the strap should buzz on its own.")
            }
            .disabled(!ready)

            AlarmSlotTestSection().disabled(!ready)
            EffectExplorerSection().disabled(!ready)

            Section {
                Button("Reboot strap", role: .destructive) { confirmReboot = true }
                    .disabled(!live.connected)
                    .confirmationDialog("Reboot the strap?", isPresented: $confirmReboot, titleVisibility: .visible) {
                        Button("Reboot", role: .destructive) { model.probeReboot() }
                    } message: {
                        Text("The strap restarts and reconnects by itself. Stored data on the strap is kept.")
                    }
            } footer: {
                Text("Stops a buzz that won't end.")
            }

            Section {
                ForEach(Array(live.log.suffix(40).reversed().enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption2.monospaced()).lineLimit(3)
                }
            } header: {
                Text("Strap log (newest first)")
            }
        }
        .navigationTitle("Strap test")
    }
}
