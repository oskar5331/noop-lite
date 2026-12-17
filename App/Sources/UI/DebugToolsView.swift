import SwiftUI
import UIKit
import DebugLog

/// Strap test → Tools → Debug log: the debug sections on their own grouped-list screen.
struct DebugToolsView: View {
    @Environment(\.theme) private var theme

    var body: some View {
        List { DebugToolsSections() }
            .groupedList()
            .navigationTitle("Debug log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(theme.bg, for: .navigationBar)
    }
}

/// Strap test → Debug: markers, test steps, notes, detail level, share/copy/clear and bug report.
/// Everything here writes only the debug log folder; it never changes how the strap is handled.
struct DebugToolsSections: View {
    @EnvironmentObject private var model: AppModel
    @State private var testName = AppModel.debugTestPresets[0]
    @State private var openTest: String?
    @State private var noteText = ""
    @State private var showNote = false
    @State private var bugText = ""
    @State private var showBug = false
    @State private var confirmClear = false
    @State private var shareFile: SharedFile?
    @State private var busy = false
    @State private var stats: DebugLogger.Stats?
    @State private var copied = false
    @State private var verbose = false

    var body: some View {
        Group {
            markSection
            testSection
            optionsSection
            filesSection
        }
    }

    private var markSection: some View {
        Section {
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                model.debugMark()
            } label: {
                Label("Mark", systemImage: "flag.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.primary)
            // Presentations hang off concrete rows, not the Group: on a Group inside a List they are
            // copied onto every section (Oskar's 2026-12-17 log had no NOTE lines after using notes).
            .onAppear {
                verbose = model.debugLogger?.verbose ?? false
                openTest = model.debugLogger?.openTestName
                stats = model.debugLogger?.stats()
            }
            ActionRow(title: "Add note…") { noteText = ""; showNote = true }
                .alert("Add note", isPresented: $showNote) {
                    TextField("What happened?", text: $noteText)
                    Button("Save") { model.debugNote(noteText) }
                    Button("Cancel", role: .cancel) {}
                }
            ActionRow(title: "Capture bug report") { bugText = ""; showBug = true }
                .disabled(busy)
                .alert("Capture bug report", isPresented: $showBug) {
                    TextField("What happened? (optional)", text: $bugText)
                    Button("Share") { share(bug: bugText) }
                    Button("Cancel", role: .cancel) {}
                }
        } header: {
            GroupHeader("Debug")
        } footer: {
            GroupFooter("Tap Mark the moment something happens.")
        }
        .groupedRows()
    }

    private var testSection: some View {
        Section {
            if let openTest {
                ValueRow(label: "Running", value: openTest)
                HStack(spacing: ThemeSpace.s2) {
                    Button("OK") { end("ok") }.buttonStyle(.secondary)
                    Button("Fail") { end("fail") }.buttonStyle(.secondary)
                    Button("Unsure") { end("unsure") }.buttonStyle(.secondary)
                }
            } else {
                Picker("Test", selection: $testName) {
                    ForEach(AppModel.debugTestPresets, id: \.self) { Text($0) }
                }
                ActionRow(title: "Start test") {
                    model.debugStartTest(testName)
                    openTest = testName
                }
            }
        } header: {
            GroupHeader("Test steps")
        }
        .groupedRows()
    }

    private var optionsSection: some View {
        Section {
            Toggle("Verbose (full frame bytes)", isOn: $verbose)
                .onChange(of: verbose) { _, on in model.debugLogger?.verbose = on }
            Toggle("Buzz strap to confirm", isOn: Binding(get: { model.confirmBuzz },
                                                          set: { model.confirmBuzz = $0 }))
        } footer: {
            GroupFooter("Leave confirm buzz off during buzz tests.")
        }
        .groupedRows()
    }

    private var filesSection: some View {
        Section {
            ActionRow(title: "Copy to clipboard") {
                UIPasteboard.general.string = model.debugLogger?.clipboardText()
                copied = true
            }
            ActionRow(title: "Share log file") { share(bug: nil) }.disabled(busy)
                .sheet(item: $shareFile) { f in ActivitySheet(items: [f.url]) }
            ActionRow(title: "Clear debug logs", destructive: true) { confirmClear = true }
                .confirmationDialog("Clear debug logs?", isPresented: $confirmClear, titleVisibility: .visible) {
                    Button("Clear", role: .destructive) {
                        model.debugLogger?.clearAll()
                        stats = model.debugLogger?.stats()
                    }
                } message: {
                    Text("Deletes debug logs only. Your health data is not affected.")
                }
            if let stats {
                ValueRow(label: "Logs on device",
                         value: "\(ByteCountFormatter.string(fromByteCount: Int64(stats.bytes), countStyle: .file)), \(stats.sessions) sessions")
            }
        } footer: {
            GroupFooter(copied ? "Copied: the running test, or the last 30 minutes. Share the file for everything."
                        : "Logs stay on this phone until you share them. Serials and Bluetooth addresses are masked.")
        }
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
