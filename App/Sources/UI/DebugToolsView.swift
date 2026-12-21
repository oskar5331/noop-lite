import SwiftUI
import UIKit
import DebugLog

/// Strap test › Tools › Debug log (the Debug log board): Record, Test step, Battery test, Share with
/// Claude, Options, Storage.
/// Everything here writes only the debug log folder; it never changes how the strap is handled (the
/// optional confirm buzz is the probe's existing x1 buzz).
struct DebugToolsView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @State private var testName = AppModel.debugTestPresets.first { $0 == "Buzz" } ?? AppModel.debugTestPresets[0]
    @State private var openTest: String?
    @State private var noteFor: DebugLogger.MarkStamp?
    @State private var bugText = ""
    @State private var showBug = false
    @State private var confirmClear = false
    @State private var shareFile: SharedFile?
    @State private var busy = false
    @State private var stats: DebugLogger.Stats?
    @State private var copied = false
    @State private var verbose = false

    var body: some View {
        List {
            Section {
                PageIntro("Records what the app and strap do, so a problem can be found later. "
                          + "Nothing here changes how the strap works.")
            }
            recordSection
            testSection
            BatteryTestSection(battery: model.battery)
            shareSection
            optionsSection
            storageSection
        }
        .groupedList()
        .listSectionSpacing(.compact)
        .navigationTitle("Debug log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(theme.bg, for: .navigationBar)
        .onAppear {
            verbose = model.debugLogger?.verbose ?? false
            openTest = model.debugLogger?.openTestName
            stats = model.debugLogger?.stats()
        }
        .sheet(item: $noteFor) { MarkNoteSheet(mark: $0).themed() }
        .sheet(item: $shareFile) { f in ActivitySheet(items: [f.url]) }
    }

    // MARK: Record

    private var recordSection: some View {
        Section {
            VStack(spacing: ThemeSpace.s2) {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    noteFor = model.debugMark()
                } label: {
                    Label("Mark", systemImage: "flag.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.primary)
                Text("Marks the moment, then asks for an optional note.\nBoth carry the same number.")
                    .textStyle(ThemeType.footnote.regular).foregroundStyle(theme.inkMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .padding(.vertical, ThemeSpace.s3)
        } header: { GroupHeader("Record") }
        .groupedRows()
    }

    private var testSection: some View {
        Section {
            if let openTest {
                DetailRow("Test step: \(openTest)", detail: "Running. End it with what you saw.")
                HStack(spacing: ThemeSpace.s2) {
                    Button("OK") { end("ok") }.buttonStyle(.pill(.plain, fill: true))
                    Button("Fail") { end("fail") }.buttonStyle(.pill(.plain, fill: true))
                    Button("Unsure") { end("unsure") }.buttonStyle(.pill(.plain, fill: true))
                }
            } else {
                DetailRow("Test step", detail: "Brackets a test: start, then OK, Fail or Unsure.") {
                    Menu {
                        Picker("Test", selection: $testName) {
                            ForEach(AppModel.debugTestPresets, id: \.self) { Text($0) }
                        }
                    } label: {
                        Text("\(testName) ▾").lineLimit(1)
                    }
                    .buttonStyle(.pill(.muted))
                    Button("Start") {
                        model.debugStartTest(testName)
                        openTest = testName
                    }
                    .buttonStyle(.pill)
                }
            }
        }
        .groupedRows()
    }

    // MARK: Share with Claude

    private var shareSection: some View {
        Section {
            DetailRow("Copy recent log", detail: "Running test, or the last 30 min. Paste into chat.") {
                Button(copied ? "Copied" : "Copy") {
                    UIPasteboard.general.string = model.debugLogger?.clipboardText()
                    copied = true
                }
                .buttonStyle(.pill)
            }
            DetailRow("Share full log", detail: "Every saved session, up to 10 MB, as one text file.") {
                Button("Share") { share(bug: nil) }.buttonStyle(.pill).disabled(busy)
            }
            DetailRow("Report a problem", detail: "Full log plus what you saw and the app's state right now.") {
                Button("Report") { bugText = ""; showBug = true }.buttonStyle(.pill).disabled(busy)
            }
            .alert("Report a problem", isPresented: $showBug) {
                TextField("What happened? (optional)", text: $bugText)
                Button("Share") { share(bug: bugText) }
                Button("Cancel", role: .cancel) {}
            }
        } header: {
            GroupHeader("Share with Claude")
        } footer: {
            GroupFooter("Serials and Bluetooth addresses are masked. Your health data export stays in "
                        + "Settings › Export.")
        }
        .groupedRows()
    }

    // MARK: Options

    private var optionsSection: some View {
        Section {
            DetailToggle(title: "Floating Mark button", detail: "Off by default. When on, Mark shows on every screen.",
                         isOn: Binding(get: { model.floatingMark.enabled }, set: { model.setFloatingMark($0) }))
            DetailToggle(title: "Full frame bytes", detail: "Bigger logs. Turn on when asked.", isOn: $verbose)
                .onChange(of: verbose) { _, on in model.debugLogger?.verbose = on }
            DetailToggle(title: "Buzz to confirm",
                         detail: "One short buzz when a mark or alarm change reaches the strap. Keep off in buzz tests.",
                         isOn: Binding(get: { model.confirmBuzz }, set: { model.confirmBuzz = $0 }))
        } header: { GroupHeader("Options") }
        .groupedRows()
    }

    // MARK: Storage

    private var storageSection: some View {
        Section {
            ValueRow(label: "Logs on this phone", value: stats.map {
                "\(ByteCountFormatter.string(fromByteCount: Int64($0.bytes), countStyle: .file)) · "
                    + "\($0.sessions) \($0.sessions == 1 ? "session" : "sessions")"
            } ?? "--")
            DetailRow("Clear debug logs", detail: "Health data is not touched.", titleColor: theme.danger) {
                Button("Clear") { confirmClear = true }.buttonStyle(.pill(.danger))
            }
            .confirmationDialog("Clear debug logs?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear", role: .destructive) {
                    model.debugLogger?.clearAll()
                    stats = model.debugLogger?.stats()
                }
            } message: {
                Text("Deletes debug logs only. Your health data is not affected.")
            }
        } header: { GroupHeader("Storage") }
        .groupedRows()
    }

    private func end(_ result: String) {
        model.debugEndTest(result: result)
        openTest = nil
    }

    private func share(bug: String?) {
        busy = true
        Task {
            shareFile = await model.debugExport(bugReport: bug).map(SharedFile.init)
            stats = model.debugLogger?.stats()
            busy = false
        }
    }
}

extension DebugLogger.MarkStamp: Identifiable {
    var id: Int { number }
}

/// The sheet after Mark (the Mark board): the mark is already saved; an optional note is logged as
/// `NOTE #N (+15 s): text` with the same N.
struct MarkNoteSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    let mark: DebugLogger.MarkStamp
    @State private var text = ""
    @State private var logLines: [String] = []
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: ThemeSpace.s4) {
            HStack(spacing: ThemeSpace.s2) {
                StateChip(text: "Mark #\(mark.number)")
                Text("\(AppModel.logTimeFormatter.string(from: mark.at)), saved")
                    .textStyle(ThemeType.callout).foregroundStyle(theme.inkMuted)
            }
            VStack(alignment: .leading, spacing: ThemeSpace.s2) {
                Text("What happened?").textStyle(ThemeType.value).foregroundStyle(theme.ink)
                TextField("", text: $text, axis: .vertical)
                    .lineLimit(ComponentMetrics.noteFieldLines, reservesSpace: true)
                    .focused($focused)
                    .textStyle(ThemeType.body)
                    .foregroundStyle(theme.ink)
                    .padding(ThemeSpace.s3)
                    .background(theme.bg, in: RoundedRectangle(cornerRadius: ThemeRadius.md, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: ThemeRadius.md, style: .continuous)
                        .strokeBorder(theme.surface2, lineWidth: ComponentMetrics.hairline))
                    .accessibilityLabel("What happened?")
                Text("Optional. The mark is already in the log.")
                    .textStyle(ThemeType.footnote.regular).foregroundStyle(theme.inkMuted)
            }
            HStack(spacing: ThemeSpace.s2) {
                Button("Skip") { dismiss() }.buttonStyle(.pill(.plain, fill: true))
                Button("Save note") {
                    model.debugNote(text, for: mark)
                    dismiss()
                }
                .buttonStyle(.pill(.accent, fill: true))
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if !logLines.isEmpty {
                VStack(alignment: .leading, spacing: ThemeSpace.s2) {
                    GroupHeader("In the log")
                    EventLog(lines: logLines)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ThemeSpace.s5)
        .padding(.top, ThemeSpace.s6)
        .background(theme.surface.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            logLines = model.debugLogger?.glanceLines(ComponentMetrics.floatingPanelLogLines) ?? []
            focused = true
        }
    }
}

struct SharedFile: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// The iOS share sheet for a file prepared on demand.
struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
