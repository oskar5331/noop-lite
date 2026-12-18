import SwiftUI
import UIKit

extension View {
    /// Shows the floating Mark pill over this screen when Debug log › Options › Floating Mark button is on.
    /// Put on the root pages and on each full sheet or cover, inside `.themed()`. `suppressed` hides the
    /// root copy while a sheet covers it, so only one pill shows.
    func floatingMarkHost(suppressed: Bool = false) -> some View {
        modifier(FloatingMarkHost(suppressed: suppressed))
    }
}

private struct FloatingMarkHost: ViewModifier {
    @EnvironmentObject private var model: AppModel
    let suppressed: Bool

    func body(content: Content) -> some View {
        content.overlay {
            if !suppressed { FloatingMarkLayer(settings: model.floatingMark) }
        }
    }
}

/// The draggable pill (tap: mark + note, hold: tools) and its held-open panel (the two floating boards).
private struct FloatingMarkLayer: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @ObservedObject var settings: FloatingMarkSettings
    @State private var drag: CGSize = .zero
    @State private var panelOpen = false
    @State private var noteFor: DebugLogger.MarkStamp?
    @State private var showDebugLog = false
    @State private var showTestStep = false
    @State private var copied = false
    @State private var logLines: [String] = []

    /// Drag distance before a touch counts as a move, so a slightly shaky tap still marks. The drag runs
    /// alongside tap and hold (not over them), so a hold opens the panel while the finger is still down.
    private static let dragStartPoints = ThemeSpace.s2
    /// Below this height the panel opens upward from the pill, above it downward.
    private static let screenMiddleFraction = 0.5

    var body: some View {
        GeometryReader { geo in
            if settings.isVisible {
                ZStack(alignment: .top) {
                    if panelOpen {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { panelOpen = false }
                            .accessibilityHidden(true)
                    }
                    placed(panelOpen ? AnyView(panel) : AnyView(pill(in: geo.size)), in: geo.size)
                }
            }
        }
        .sheet(item: $noteFor) { MarkNoteSheet(mark: $0).themed() }
        .sheet(isPresented: $showDebugLog) { NavigationStack { DebugToolsView() }.themed() }
        .confirmationDialog(openTest.map { "End \($0)" } ?? "Start a test step", isPresented: $showTestStep,
                            titleVisibility: .visible) { testStepButtons }
    }

    // MARK: Placement

    private var centerFraction: Double { settings.heightFraction }

    /// Pins `content` to the pill's edge at the pill's height. In the lower half a taller panel grows up
    /// from the pill; in the upper half it grows down, so it never leaves the screen.
    private func placed(_ content: some View, in size: CGSize) -> some View {
        let half = ComponentMetrics.floatingPillHeight / 2
        let centerY = centerFraction * size.height + (panelOpen ? 0 : drag.height)
        let lowerHalf = centerFraction > Self.screenMiddleFraction
        return VStack(spacing: 0) {
            if lowerHalf {
                Spacer(minLength: 0)
                content
                Color.clear.frame(height: max(size.height - centerY - half, 0))
            } else {
                Color.clear.frame(height: max(centerY - half, 0))
                content
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: settings.onRight ? .trailing : .leading)
        .padding(.horizontal, ThemeSpace.s5)
    }

    // MARK: Pill

    private func pill(in size: CGSize) -> some View {
        HStack(spacing: ThemeSpace.s2) {
            Image(systemName: "flag.fill").foregroundStyle(theme.accent)
            if settings.lastMarkNumber > 0 {
                Text("#\(settings.lastMarkNumber)").foregroundStyle(theme.ink)
            }
        }
        .textStyle(ThemeType.callout.semibold)
        .padding(.horizontal, ThemeSpace.s4)
        .frame(minWidth: ComponentMetrics.floatingPillHeight, minHeight: ComponentMetrics.floatingPillHeight)
        .background(theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.surface2, lineWidth: ComponentMetrics.hairline))
        .contentShape(Capsule())
        .offset(x: drag.width)
        .onTapGesture { mark() }
        .onLongPressGesture(minimumDuration: ComponentMetrics.floatingHoldSeconds) { openPanel() }
        .simultaneousGesture(
            DragGesture(minimumDistance: Self.dragStartPoints)
                .onChanged { drag = $0.translation }
                .onEnded { value in
                    let half = ComponentMetrics.floatingPillHeight / 2
                    let startX = settings.onRight ? size.width - ThemeSpace.s5 - half : ThemeSpace.s5 + half
                    let endPoint = CGPoint(x: startX + value.translation.width,
                                           y: centerFraction * size.height + value.translation.height)
                    settings.dropped(at: endPoint, in: size)
                    drag = .zero
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(settings.lastMarkNumber > 0 ? "Mark, last #\(settings.lastMarkNumber)" : "Mark")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { mark() }
        .accessibilityAction(named: "Debug tools") { openPanel() }
    }

    // MARK: Panel

    private var panel: some View {
        VStack(spacing: ThemeSpace.s2) {
            EventLog(lines: Array(logLines.reversed()))
            Grid(horizontalSpacing: ThemeSpace.s2, verticalSpacing: ThemeSpace.s2) {
                GridRow {
                    Button("Mark") { panelOpen = false; mark() }.buttonStyle(.pill(.accent, fill: true))
                    Button(copied ? "Copied" : "Copy log") {
                        UIPasteboard.general.string = model.debugLogger?.clipboardText()
                        copied = true
                    }
                    .buttonStyle(.pill(.plain, fill: true))
                }
                GridRow {
                    Button("Test step") { panelOpen = false; showTestStep = true }
                        .buttonStyle(.pill(.plain, fill: true))
                    Button("Debug log") { panelOpen = false; showDebugLog = true }
                        .buttonStyle(.pill(.plain, fill: true))
                }
            }
            Button("Hide until next launch") {
                panelOpen = false
                model.hideFloatingMarkThisLaunch()
            }
            .buttonStyle(.pill(.ghost, fill: true))
        }
        .padding(ThemeSpace.s3 + ThemeSpace.s1 / 2)
        .frame(width: ComponentMetrics.floatingPanelWidth)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: ThemeRadius.xl, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ThemeRadius.xl, style: .continuous)
            .strokeBorder(theme.surface2, lineWidth: ComponentMetrics.hairline))
    }

    // MARK: Test step

    private var openTest: String? { model.debugLogger?.openTestName }

    @ViewBuilder
    private var testStepButtons: some View {
        if openTest != nil {
            Button("OK") { model.debugEndTest(result: "ok") }
            Button("Fail") { model.debugEndTest(result: "fail") }
            Button("Unsure") { model.debugEndTest(result: "unsure") }
        } else {
            ForEach(AppModel.debugTestPresets, id: \.self) { name in
                Button(name) { model.debugStartTest(name) }
            }
        }
        Button("Cancel", role: .cancel) {}
    }

    // MARK: Actions

    private func mark() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        noteFor = model.debugMark()
    }

    private func openPanel() {
        logLines = model.debugLogger?.glanceLines(ComponentMetrics.floatingPanelLogLines) ?? []
        copied = false
        panelOpen = true
    }
}
