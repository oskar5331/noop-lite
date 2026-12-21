import SwiftUI
import DebugLog

/// Settings (sheet from the gear): strap, export, sync, appearance, Now ring and storage, experiments.
struct SettingsView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    @EnvironmentObject private var repo: Repository
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ThemeChoice.storageKey) private var themeChoice: ThemeChoice = .dark

    @State private var confirmForget = false
    @State private var confirmRepair = false
    @State private var exportFormat: Repository.ExportFormat = .csv
    @State private var exportRange: ExportRange = .month
    @State private var exportError: String?
    @State private var logError: String?
    @State private var preparing = false
    @State private var shareFiles: SharedFiles?
    @State private var dbBytes: Int64?

    var body: some View {
        NavigationStack {
            List {
                strapSection
                exportSection
                syncSection
                notificationsSection
                appearanceSection
                storageSection
                experimentsSection
                Section {
                    ValueRow(label: "Build", value: BuildLabel.current)
                        .textSelection(.enabled)
                }
                .groupedRows()
            }
            .groupedList()
            .navigationTitle("Settings")
            .toolbarBackground(theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    IconButton(systemImage: "xmark", label: "Close settings", tint: theme.ink) { dismiss() }
                }
            }
        }
        .sheet(item: $shareFiles) { f in ActivitySheet(items: f.urls) }
        .task {
            dbBytes = await repo.databaseSizeBytes()
            await repo.refreshCoverage()
        }
    }

    // MARK: Strap

    private var strapSection: some View {
        Section {
            ValueRow(label: live.advertisingName ?? "WHOOP 5.0", value: live.connected ? "Connected" : "Not connected")
            if let pct = live.batteryPct {
                ValueRow(label: "Strap battery",
                         value: "\(Int(pct.rounded()))%" + (live.charging == true ? " · charging" : ""))
            }
            if let pack = GlanceText.packPercent(live.packSocPct) {
                ValueRow(label: "Battery pack", value: pack)
            }
            ValueRow(label: "Firmware", value: live.strapFirmware ?? "--")
            if let hint = live.reconnectGuide ?? live.pairingHint {
                Text(hint).textStyle(ThemeType.callout).foregroundStyle(theme.warning)
            }
            if live.connected || live.bonded {
                ActionRow(title: "Re-pair") { confirmRepair = true }
                    .confirmationDialog("Pair the strap again?", isPresented: $confirmRepair, titleVisibility: .visible) {
                        Button("Re-pair") {
                            model.forgetStrap()
                            model.scan()
                        }
                    } message: {
                        Text("Put the strap in pairing mode. Stored data stays.")
                    }
            } else {
                ActionRow(title: "Pair strap") { model.scan() }
            }
            ActionRow(title: "Forget strap", destructive: true) { confirmForget = true }
                .confirmationDialog("Forget this strap?", isPresented: $confirmForget, titleVisibility: .visible) {
                    Button("Forget", role: .destructive) { model.forgetStrap() }
                } message: {
                    Text("Stored data stays.")
                }
        } header: {
            GroupHeader("Strap")
        }
        .groupedRows()
    }

    // MARK: Export

    private var exportSection: some View {
        Section {
            SegmentedControl(label: "Format", options: [Repository.ExportFormat.csv, .json],
                             title: { $0 == .csv ? "CSV" : "JSON" }, selection: $exportFormat)
            Picker("Range", selection: $exportRange) {
                ForEach(ExportRange.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            Button(action: export) {
                HStack(spacing: ThemeSpace.s2) {
                    if preparing { ProgressView().tint(theme.onAccent) } else { Image(systemName: "square.and.arrow.up") }
                    Text("Export")
                }
            }
            .buttonStyle(.primary)
            .disabled(preparing)
            if let exportError { Text(exportError).textStyle(ThemeType.callout).foregroundStyle(theme.danger) }
        } header: {
            GroupHeader("Export")
        }
        .groupedRows()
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
            Toggle("Live HR in background", isOn: $model.continuousSync)
            Text(model.continuousSync
                 ? "Every beat is kept while the phone is locked. Uses more battery."
                 : "Live heart rate stops when you leave the app. History still syncs.")
                .textStyle(ThemeType.callout).foregroundStyle(theme.inkMuted)
            Toggle("Motion stream while open", isOn: $model.liveMotion)
            Toggle("Broadcast heart rate", isOn: $model.broadcastHr)
            if let status = live.broadcastHrStatus {
                ValueRow(label: "Broadcast", value: status)
            }
            if let c = repo.todayCoverage {
                ValueRow(label: "Heart rate today", value: "\(c.percent)%")
            }
        } header: {
            GroupHeader("Sync")
        }
        .groupedRows()
    }

    // MARK: Notifications

    private var notificationsSection: some View {
        Section {
            Toggle("Strap off reminder", isOn: $model.strapOffReminderOn)
            if model.strapOffReminderOn {
                SegmentedControl(label: "Remind after", options: StrapOffReminderPlan.delayChoicesMinutes,
                                 title: { "\($0)" }, selection: $model.strapOffDelayMinutes)
            }
            Toggle("Strap charged", isOn: $model.chargedAlertOn)
            Toggle("Low battery", isOn: $model.lowBatteryAlertOn)
            if GlanceText.showsNotificationsOff(
                blocked: model.notificationsBlocked,
                anySwitchOn: model.strapOffReminderOn || model.chargedAlertOn || model.lowBatteryAlertOn) {
                Text("Notifications are off in iOS Settings")
                    .textStyle(ThemeType.body).foregroundStyle(theme.warning)
                ActionRow(title: "Open iOS Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
        } header: {
            GroupHeader("Notifications")
        } footer: {
            // The caption names the segment unit, so the segments stay bare numbers (final mockup).
            Text("Not while the strap charges. Minutes off the wrist.")
                .textStyle(ThemeType.callout).foregroundStyle(theme.inkMuted)
        }
        .groupedRows()
    }

    // MARK: Appearance

    private var appearanceSection: some View {
        Section {
            SegmentedControl(label: "Appearance", options: ThemeChoice.allCases, title: \.title,
                             selection: $themeChoice)
        } header: {
            GroupHeader("Appearance")
        }
        .groupedRows()
    }

    // MARK: Ring and storage

    private var storageSection: some View {
        Section {
            NavigationLink {
                RingTrackerView()
            } label: {
                ValueRow(label: "Ring around heart rate", value: model.ringTracker.title)
            }
            ValueRow(label: "Used on this iPhone",
                     value: dbBytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "--")
            ActionRow(title: "Share strap log", action: shareLog)
            if let logError { Text(logError).textStyle(ThemeType.callout).foregroundStyle(theme.danger) }
        } header: {
            GroupHeader("Home screen and storage")
        }
        .groupedRows()
    }

    private func shareLog() {
        logError = nil
        do {
            shareFiles = SharedFiles(urls: [try model.exportLogFile()])
        } catch {
            logError = error.localizedDescription
        }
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
                        .foregroundStyle(theme.accent)
                }
            }
        } header: {
            GroupHeader("Experiments")
        }
        .groupedRows()
    }
}

struct SharedFiles: Identifiable {
    let urls: [URL]
    var id: String { urls.map(\.absoluteString).joined(separator: "|") }
}

/// Settings → Ring around heart rate.
struct RingTrackerView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List {
            Section {
                ForEach(RingTracker.allCases) { t in
                    Button {
                        model.ringTracker = t
                    } label: {
                        HStack {
                            Text(t.title).foregroundStyle(theme.ink)
                            Spacer()
                            if model.ringTracker == t {
                                Image(systemName: "checkmark").foregroundStyle(theme.accent)
                            }
                        }
                    }
                }
            }
            .groupedRows()
            if model.ringTracker == .steps {
                Section {
                    Stepper(value: $model.stepGoal, in: RingProgress.stepGoalRange, step: RingProgress.stepGoalStep) {
                        ValueRow(label: "Step goal", value: RingProgress.grouped(model.stepGoal))
                    }
                }
                .groupedRows()
            }
        }
        .groupedList()
        .navigationTitle("Ring around heart rate")
        .navigationBarTitleDisplayMode(.inline)
    }
}
