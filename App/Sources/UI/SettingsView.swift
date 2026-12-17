import SwiftUI

/// Settings (sheet from the gear): strap, export, sync, Now ring and storage, experiments.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    @EnvironmentObject private var repo: Repository
    @Environment(\.dismiss) private var dismiss

    @State private var confirmForget = false
    @State private var confirmRepair = false
    @State private var exportFormat: Repository.ExportFormat = .csv
    @State private var exportRange: ExportRange = .month
    @State private var exportError: String?
    @State private var preparing = false
    @State private var shareFiles: SharedFiles?
    @State private var dbBytes: Int64?

    var body: some View {
        NavigationStack {
            List {
                strapSection
                exportSection
                syncSection
                storageSection
                experimentsSection
            }
            .glanceList()
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    CircleIconButton(systemImage: "xmark", label: "Close settings", tint: Glance.text) { dismiss() }
                }
            }
        }
        .tint(Glance.accent)
        .sheet(item: $shareFiles) { f in ActivitySheet(items: f.urls) }
        .task {
            dbBytes = await repo.databaseSizeBytes()
            await repo.refreshCoverage()
        }
    }

    // MARK: Strap

    private var strapSection: some View {
        Section {
            LabeledContent(live.advertisingName ?? "WHOOP 5.0", value: live.connected ? "Connected" : "Not connected")
            LabeledContent("Firmware", value: live.strapFirmware ?? "--")
            if let hint = live.reconnectGuide ?? live.pairingHint {
                Text(hint).font(.footnote).foregroundStyle(Glance.warning)
            }
            if live.connected || live.bonded {
                Button("Re-pair") { confirmRepair = true }
                    .foregroundStyle(Glance.accent)
                    .confirmationDialog("Pair the strap again?", isPresented: $confirmRepair, titleVisibility: .visible) {
                        Button("Re-pair") {
                            model.forgetStrap()
                            model.scan()
                        }
                    } message: {
                        Text("Put the strap in pairing mode. Stored data stays.")
                    }
            } else {
                Button("Pair strap") { model.scan() }
                    .foregroundStyle(Glance.accent)
            }
            Button("Forget strap", role: .destructive) { confirmForget = true }
                .foregroundStyle(Glance.destructive)
                .confirmationDialog("Forget this strap?", isPresented: $confirmForget, titleVisibility: .visible) {
                    Button("Forget", role: .destructive) { model.forgetStrap() }
                } message: {
                    Text("Stored data stays.")
                }
        } header: {
            Text("Strap")
        }
        .glanceRow()
    }

    // MARK: Export

    private var exportSection: some View {
        Section {
            Picker("Format", selection: $exportFormat) {
                Text("CSV").tag(Repository.ExportFormat.csv)
                Text("JSON").tag(Repository.ExportFormat.json)
            }
            .pickerStyle(.segmented)
            Picker("Range", selection: $exportRange) {
                ForEach(ExportRange.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            Button {
                export()
            } label: {
                HStack(spacing: 8) {
                    if preparing { ProgressView().tint(Glance.onAccent) } else { Image(systemName: "square.and.arrow.up") }
                    Text("Export")
                }
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Glance.onAccent)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(Glance.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(preparing)
            if let exportError { Text(exportError).font(.footnote).foregroundStyle(Glance.destructive) }
        } header: {
            Text("Export")
        }
        .glanceRow()
    }

    private func export() {
        preparing = true
        exportError = nil
        Task {
            defer { preparing = false }
            do {
                await repo.refresh()
                shareFiles = SharedFiles(urls: try await repo.export(exportFormat, days: exportRange.days))
            } catch {
                exportError = error.localizedDescription
            }
        }
    }

    // MARK: Sync

    private var syncSection: some View {
        Section {
            Toggle("Continuous sync", isOn: $model.continuousSync)
            Toggle("Motion stream while open", isOn: $model.liveMotion)
            Toggle("Broadcast heart rate", isOn: $model.broadcastHr)
            if let status = live.broadcastHrStatus {
                LabeledContent("Broadcast", value: status)
            }
            if let c = repo.todayCoverage {
                LabeledContent("Heart rate today", value: "\(c.percent)%")
            }
        } header: {
            Text("Sync")
        }
        .glanceRow()
    }

    // MARK: Ring and storage

    private var storageSection: some View {
        Section {
            NavigationLink {
                RingTrackerView()
            } label: {
                LabeledContent("Ring around heart rate", value: model.ringTracker.title)
            }
            LabeledContent("Used on this iPhone",
                           value: dbBytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "--")
            Button("Share strap log") {
                if let url = try? model.exportLogFile() { shareFiles = SharedFiles(urls: [url]) }
            }
        } header: {
            Text("Home screen and storage")
        }
        .glanceRow()
    }

    // MARK: Experiments

    private var experimentsSection: some View {
        Section {
            Toggle("Strap test", isOn: $model.experimentsEnabled)
            if model.experimentsEnabled {
                NavigationLink {
                    StrapTestView()
                } label: {
                    Label("Open strap test", systemImage: "flask")
                        .foregroundStyle(Glance.accent)
                }
            }
        } header: {
            Text("Experiments")
        }
        .glanceRow()
    }
}

struct SharedFiles: Identifiable {
    let urls: [URL]
    var id: String { urls.map(\.absoluteString).joined(separator: "|") }
}

/// Settings → Ring around heart rate.
struct RingTrackerView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List {
            Section {
                ForEach(RingTracker.allCases) { t in
                    Button {
                        model.ringTracker = t
                    } label: {
                        HStack {
                            Text(t.title).foregroundStyle(Glance.text)
                            Spacer()
                            if model.ringTracker == t {
                                Image(systemName: "checkmark").foregroundStyle(Glance.accent)
                            }
                        }
                    }
                }
            }
            .glanceRow()
            if model.ringTracker == .steps {
                Section {
                    Stepper(value: $model.stepGoal, in: 1_000...50_000, step: 500) {
                        LabeledContent("Step goal", value: RingProgress.grouped(model.stepGoal))
                    }
                }
                .glanceRow()
            }
        }
        .glanceList()
        .navigationTitle("Ring around heart rate")
        .navigationBarTitleDisplayMode(.inline)
    }
}
