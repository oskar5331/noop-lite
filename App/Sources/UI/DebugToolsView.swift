import SwiftUI
import UIKit
import DebugLog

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
            Section {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    model.debugMark()
                } label: {
                    Label("Mark", systemImage: "flag.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                // Presentations hang off concrete rows, not the Group: on a Group inside a Form they are
                // copied onto every section (Oskar's 2026-12-17 log had no NOTE lines after using notes).
                .onAppear {
                    verbose = model.debugLogger?.verbose ?? false
                    openTest = model.debugLogger?.openTestName
                    stats = model.debugLogger?.stats()
                }
                Button("Add note…") { noteText = ""; showNote = true }
                    .alert("Add note", isPresented: $showNote) {
                        TextField("What happened?", text: $noteText)
                        Button("Save") { model.debugNote(noteText) }
                        Button("Cancel", role: .cancel) {}
                    }
                Button {
                    bugText = ""; showBug = true
                } label: {
                    Label("Capture bug report", systemImage: "ladybug")
                }
                .disabled(busy)
                .alert("Capture bug report", isPresented: $showBug) {
                    TextField("What happened? (optional)", text: $bugText)
                    Button("Share") { share(bug: bugText) }
                    Button("Cancel", role: .cancel) {}
                }
            } header: {
                Text("Debug")
            } footer: {
                Text("Tap Mark the moment something happens (for example when the strap buzzes), so the log lines up with what you felt.")
            }

            Section {
                if let openTest {
                    LabeledContent("Running", value: openTest)
                    HStack {
                        Button("OK") { end("ok") }.buttonStyle(.bordered)
                        Button("Fail") { end("fail") }.buttonStyle(.bordered)
                        Button("Unsure") { end("unsure") }.buttonStyle(.bordered)
                    }
                } else {
                    Picker("Test", selection: $testName) {
                        ForEach(AppModel.debugTestPresets, id: \.self) { Text($0) }
                    }
                    Button("Start test") {
                        model.debugStartTest(testName)
                        openTest = testName
                    }
                }
            } header: {
                Text("Test steps")
            } footer: {
                Text("End the test with how it went. Copy then takes just this test.")
            }

            Section {
                Toggle("Verbose (full frame bytes)", isOn: $verbose)
                    .onChange(of: verbose) { _, on in model.debugLogger?.verbose = on }
                Toggle("Buzz strap to confirm", isOn: Binding(get: { model.confirmBuzz },
                                                              set: { model.confirmBuzz = $0 }))
            } footer: {
                Text("Verbose stays on until you turn it off. Confirm buzz gives one short buzz when a mark, test step or alarm change from the phone reaches the strap; leave it off during buzz tests.")
            }

            Section {
                Button("Copy to clipboard") {
                    UIPasteboard.general.string = model.debugLogger?.clipboardText()
                    copied = true
                }
                Button("Share log file") { share(bug: nil) }.disabled(busy)
                    .sheet(item: $shareFile) { f in ActivitySheet(items: [f.url]) }
                Button("Clear debug logs", role: .destructive) { confirmClear = true }
                    .confirmationDialog("Clear debug logs?", isPresented: $confirmClear, titleVisibility: .visible) {
                        Button("Clear", role: .destructive) {
                            model.debugLogger?.clearAll()
                            stats = model.debugLogger?.stats()
                        }
                    } message: {
                        Text("Deletes debug logs only. Your health data is not affected.")
                    }
                if let stats {
                    LabeledContent("Logs on device",
                                   value: "\(ByteCountFormatter.string(fromByteCount: Int64(stats.bytes), countStyle: .file)), \(stats.sessions) sessions")
                }
            } footer: {
                Text(copied ? "Copied: the running test, or the last 30 minutes. Share the file for everything."
                     : "Logs stay on this phone until you share them. Serials and Bluetooth addresses are masked.")
            }
        }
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
