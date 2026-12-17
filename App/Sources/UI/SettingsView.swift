import SwiftUI
import DebugLog

/// Pair / forget the strap, the silent haptic alarm, data export and the strap log.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    @EnvironmentObject private var repo: Repository

    @State private var confirmForget = false
    @State private var exportURLs: [URL] = []
    @State private var exportError: String?
    @State private var preparing = false
    @State private var logURL: URL?

    var body: some View {
        NavigationStack {
            Form {
                strapSection
                syncSection
                alarmSection
                exportSection
                logSection
                experimentsSection
                Section {
                    LabeledContent("Build", value: BuildLabel.current)
                        .textSelection(.enabled)
                    Text("noop-lite keeps everything on this iPhone. No account, no network.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }

    private var strapSection: some View {
        Section {
            Picker("Strap", selection: $model.selectedModel) {
                ForEach(WhoopModel.allCases) { Text($0.displayName).tag($0) }
            }
            LabeledContent("Status", value: live.connectionStatusLabel)
            if live.connected {
                Button("Disconnect") { model.disconnect() }
                Button("Buzz strap") { model.buzz() }
                    .disabled(!live.encryptedBond)
            } else {
                Button("Scan and pair") { model.scan() }
            }
            Button("Forget strap", role: .destructive) { confirmForget = true }
                .confirmationDialog("Forget this strap?", isPresented: $confirmForget, titleVisibility: .visible) {
                    Button("Forget", role: .destructive) { model.forgetStrap() }
                } message: {
                    Text("Stops auto-reconnect and drops the link. Stored data stays. Put the strap in pairing mode to pair again.")
                }
        } header: {
            Text("Strap")
        } footer: {
            Text("To pair: close the official WHOOP app (or turn its Bluetooth off), put the strap in pairing mode, then tap Scan and pair. iOS asks to pair once.")
        }
    }

    private var syncSection: some View {
        Section {
            Toggle("Continuous sync", isOn: $model.continuousSync)
            Toggle("Motion stream while open", isOn: $model.liveMotion)
            Toggle("Broadcast heart rate", isOn: $model.broadcastHr)
            if let status = live.broadcastHrStatus {
                LabeledContent("Broadcast", value: status)
            }
            if let c = repo.todayCoverage {
                LabeledContent("Heart rate today", value: "\(c.percent)% of minutes")
                LabeledContent("Longest gap", value: c.longestGapMinutes == 0 ? "None" : "\(c.longestGapMinutes) min")
            }
        } header: {
            Text("Sync")
        } footer: {
            Text("Continuous sync keeps live heart rate and beat-to-beat data on in the background and pulls history every 5 minutes. The motion stream sends 100 readings a second while the app is open. Broadcast lets other apps and gym equipment read the strap's heart rate. All three use more strap battery.")
        }
        .task { await repo.refreshCoverage() }
    }

    private var alarmTime: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: model.alarmMinutes / 60, minute: model.alarmMinutes % 60,
                                      second: 0, of: Date()) ?? Date()
            },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                model.alarmMinutes = (c.hour ?? 7) * 60 + (c.minute ?? 0)
                if model.alarmEnabled { model.applySmartAlarm() }
            })
    }

    private var alarmSection: some View {
        Section {
            Toggle("Silent alarm", isOn: Binding(
                get: { model.alarmEnabled },
                set: { model.alarmEnabled = $0; model.applySmartAlarm() }))
            DatePicker("Wake time", selection: alarmTime, displayedComponents: .hourAndMinute)
                .disabled(!model.alarmEnabled)
        } header: {
            Text("Haptic alarm")
        } footer: {
            Text("The strap vibrates at the wake time, even if the phone is asleep. Re-armed daily and on every reconnect. Experimental on WHOOP 5.0: check the strap log for the \"Alarm:\" readback line.")
        }
    }

    private var exportSection: some View {
        Section {
            HStack {
                Button("Prepare CSV") { prepare(.csv) }
                Spacer()
                Button("Prepare JSON") { prepare(.json) }
            }
            .buttonStyle(.borderless)
            .disabled(preparing)
            if !exportURLs.isEmpty {
                ShareLink(items: exportURLs) {
                    Label("Share \(exportURLs.count == 1 ? exportURLs[0].lastPathComponent : "\(exportURLs.count) files")",
                          systemImage: "square.and.arrow.up")
                }
            }
            if let exportError { Text(exportError).font(.footnote).foregroundStyle(.red) }
        } header: {
            Text("Export (last 30 days)")
        }
    }

    private var logSection: some View {
        Section {
            Button("Prepare strap log") {
                logURL = try? model.exportLogFile()
            }
            if let logURL {
                ShareLink(item: logURL) { Label("Share strap log", systemImage: "doc.text") }
            }
        } header: {
            Text("Diagnostics")
        } footer: {
            Text("The strap log is what to send when something doesn't work. Serials and Bluetooth addresses are masked.")
        }
    }

    private var experimentsSection: some View {
        Section {
            Toggle("Experiments", isOn: $model.experimentsEnabled)
            if model.experimentsEnabled {
                NavigationLink("Strap test") { StrapTestView() }
            }
        } footer: {
            Text("Tools for checking what the strap really does: buzz counts, a test alarm, double-tap. Off by default.")
        }
    }

    private func prepare(_ format: Repository.ExportFormat) {
        preparing = true
        exportError = nil
        Task {
            defer { preparing = false }
            do {
                await repo.refresh()
                exportURLs = try await repo.export(format)
            } catch {
                exportURLs = []
                exportError = error.localizedDescription
            }
        }
    }
}
