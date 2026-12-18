import SwiftUI

/// The New workout sheet: activity, strap placement, recording and mark options, then Start.
struct WorkoutSetupView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @State private var setup = WorkoutSetup.load(UserDefaults.standard)
    @State private var activity: String?
    @State private var editingRest = false
    @State private var restChoice = WorkoutText.defaultRestSeconds
    @State private var starting = false
    @State private var startFailed = false

    var body: some View {
        NavigationStack {
            List {
                activitySection
                placementSection
                recordingSection
                marksSection
            }
            .groupedList()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("New workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(theme.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    IconButton(systemImage: "xmark", label: "Close", tint: theme.ink) { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) { startBar }
        }
        .sheet(isPresented: $editingRest) { restSheet.themed() }
    }

    // MARK: Groups

    private var activitySection: some View {
        Section {
            NavigationLink {
                WorkoutTypePicker(selection: $activity)
            } label: {
                Text(activity ?? "None").foregroundStyle(activity == nil ? theme.inkMuted : theme.ink)
            }
        } header: {
            GroupHeader("Activity")
        }
        .groupedRows()
    }

    private var placementSection: some View {
        Section {
            // One row per choice (not a segmented control): four labels didn't fit one row, and a row of
            // buttons inside a List row could take the wrong tap (run 77 and 110 showed another placement).
            ForEach(WorkoutPlacement.allCases, id: \.self) { placement in
                Button {
                    setup.placement = placement
                } label: {
                    HStack {
                        Text(placement.displayName).foregroundStyle(theme.ink)
                        Spacer()
                        if setup.placement == placement {
                            Image(systemName: "checkmark").foregroundStyle(theme.accent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(setup.placement == placement ? .isSelected : [])
            }
        } header: {
            GroupHeader("Strap placement")
        }
        .groupedRows()
    }

    private var recordingSection: some View {
        Section {
            Toggle("Heavy data (raw motion, optical)", isOn: $setup.heavyData)
            Toggle("Buzz on start and end", isOn: $setup.buzzOnStartEnd)
        } header: {
            GroupHeader("Recording")
        }
        .groupedRows()
    }

    private var marksSection: some View {
        Section {
            Toggle("Double-tap strap to mark", isOn: $setup.doubleTapMarks)
            Toggle("Rest timer after a mark", isOn: $setup.restTimerOn)
            if setup.restTimerOn { restRow }
        } header: {
            GroupHeader("Marks")
        }
        .groupedRows()
    }

    private var restRow: some View {
        Button {
            restChoice = WorkoutText.nearestRestChoice(setup.restSeconds)
            editingRest = true
        } label: {
            HStack(spacing: ThemeSpace.s2) {
                Text("Rest time").foregroundStyle(theme.ink)
                Spacer(minLength: ThemeSpace.s2)
                Text(setup.restSeconds.map { WorkoutText.duration(seconds: $0) } ?? "Set time")
                    .textStyle(ThemeType.callout)
                    .foregroundStyle(setup.restSeconds == nil ? theme.accent : theme.inkMuted)
                    .monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Rest time

    private var restSheet: some View {
        VStack(spacing: ThemeSpace.s4) {
            Picker("Rest time", selection: $restChoice) {
                ForEach(WorkoutText.restChoices, id: \.self) { seconds in
                    Text(WorkoutText.duration(seconds: seconds)).tag(seconds)
                }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            Button("Done") {
                setup.restSeconds = restChoice
                editingRest = false
            }
            .buttonStyle(.primary)
        }
        .padding(ThemeSpace.s5)
        .presentationDetents([.height(ComponentMetrics.timeSheetHeight)])
        .presentationBackground(theme.bg)
    }

    // MARK: Start

    private var startBar: some View {
        VStack(spacing: ThemeSpace.s2) {
            if !setup.canStart {
                Text("Set a rest time to start").textStyle(ThemeType.footnote).foregroundStyle(theme.warning)
            } else if startFailed {
                Text("Couldn't start. Try again.").textStyle(ThemeType.footnote).foregroundStyle(theme.warning)
            }
            Button("Start", action: start)
                .buttonStyle(.primary)
                .disabled(!setup.canStart || starting)
        }
        .padding(.horizontal, ThemeSpace.s5)
        .padding(.vertical, ThemeSpace.s3)
        .background(theme.bg)
    }

    /// RootView presents the recording once the workout is active, after this sheet has gone.
    private func start() {
        starting = true
        startFailed = false
        Task {
            let launch = await model.startWorkout(setup: setup, activity: activity)
            starting = false
            if launch == .recording { dismiss() } else { startFailed = true }
        }
    }
}
