import SwiftUI

/// Full-screen "your alarm is ringing": label, big time, a pulsing strap and Stop. The buzz itself stops
/// with a double-tap on the strap; Stop only dismisses the phone side.
struct AlarmRingingView: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let label: String
    let time: String
    let onStop: () -> Void
    @State private var pulsing = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: ThemeSpace.s3) {
                Text(label).textStyle(ThemeType.headline).foregroundStyle(theme.inkMuted)
                Text(time)
                    .textStyle(ThemeType.displayTime)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(ComponentMetrics.displayMinScale)
                pulse.padding(.top, ThemeSpace.s12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, ThemeSpace.s5)
            VStack(spacing: ThemeSpace.s4) {
                Text("Double-tap the strap to stop").textStyle(ThemeType.callout).foregroundStyle(theme.inkMuted)
                Button("Stop", action: onStop)
                    .buttonStyle(.primary)
                    .frame(minHeight: ComponentMetrics.ringingStopHeight)
            }
            .padding(.horizontal, ThemeSpace.s4)
            .padding(.bottom, ThemeSpace.s12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.bg.ignoresSafeArea())
        .foregroundStyle(theme.ink)
        .accessibilityElement(children: .contain)
        .onAppear {
            guard !reduceMotion else { return }
            pulsing = true
        }
    }

    private var pulse: some View {
        ZStack {
            ring(delay: 0)
            if !reduceMotion { ring(delay: ComponentMetrics.ringingPulseSeconds / 2) }
            Image(systemName: "applewatch.radiowaves.left.and.right")
                .font(.system(size: ComponentMetrics.ringingDiscGlyph, weight: .medium))
                .foregroundStyle(theme.accent)
                .frame(width: ComponentMetrics.ringingDisc, height: ComponentMetrics.ringingDisc)
                .background(theme.surface, in: Circle())
                .accessibilityHidden(true)
        }
        .frame(width: ComponentMetrics.ringingPulseArea, height: ComponentMetrics.ringingPulseArea)
    }

    /// An expanding, fading ring; with Reduce Motion a single static one.
    private func ring(delay: Double) -> some View {
        let animated = pulsing && !reduceMotion
        let scale = reduceMotion ? ComponentMetrics.ringingStaticScale
            : (animated ? ComponentMetrics.ringingPulseEndScale : ComponentMetrics.ringingPulseStartScale)
        let opacity = reduceMotion ? ComponentMetrics.ringingStaticOpacity
            : (animated ? 0 : ComponentMetrics.ringingPulseStartOpacity)
        return Circle()
            .strokeBorder(theme.accent, lineWidth: ComponentMetrics.ringingPulseLine)
            .scaleEffect(scale)
            .opacity(opacity)
            .animation(reduceMotion ? nil : .easeOut(duration: ComponentMetrics.ringingPulseSeconds)
                .repeatForever(autoreverses: false).delay(delay), value: pulsing)
    }
}

/// Presents the ringing screen over whatever page is open. A cover cannot present over a sheet, so open
/// sheets are closed first and the cover follows once they are gone.
struct AlarmRingingPresentation: ViewModifier {
    @EnvironmentObject private var model: AppModel
    let sheetOpen: Bool
    let closeSheets: () -> Void
    /// True while the workout recording cover is up (the ring closes it).
    let recordingOpen: Bool
    let reopenRecording: () -> Void
    @State private var showCover = false
    @State private var closedRecording = false
    private let calendar = Calendar.autoupdatingCurrent

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $showCover) {
                AlarmRingingView(label: label, time: time, onStop: { model.stopRinging() }).floatingMarkHost().themed()
            }
            .onChange(of: model.ringing != nil, initial: true) { _, ringing in
                if ringing { present() } else { ringEnded() }
            }
    }

    private var label: String {
        let ids = Set(model.ringing?.alarmIds ?? [])
        return AlarmListText.ringingLabel(model.alarms.filter { ids.contains($0.id) }.map(\.label))
    }

    private var time: String {
        model.ringing.map { AlarmListText.ringingTime(fire: $0.fireAt, calendar: calendar) } ?? ""
    }

    /// The ring closed the workout recording; a workout still running gets its screen back.
    private func ringEnded() {
        showCover = false
        guard closedRecording else { return }
        closedRecording = false
        guard model.workout.active != nil else { return }
        Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: UInt64(ComponentMetrics.sheetDismissSeconds * 1_000_000_000))
                reopenRecording()
            } catch {
                // Cancelled with the view; nothing to reopen.
            }
        }
    }

    private func present() {
        closedRecording = closedRecording || recordingOpen
        guard sheetOpen else { showCover = true; return }
        closeSheets()
        Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: UInt64(ComponentMetrics.sheetDismissSeconds * 1_000_000_000))
                showCover = model.ringing != nil
            } catch {
                // Cancelled with the view; nothing to present.
            }
        }
    }
}
