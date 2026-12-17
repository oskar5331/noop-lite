import SwiftUI

/// The heart of Now: heart rate in display-hero inside a 300 pt ring. Track surface-2, progress in
/// tracker. The pulse button (heart icon on surface) at the top right opens Live.
struct TrackerRing: View {
    @Environment(\.theme) private var theme
    /// Ring fill 0...1, or nil to draw no ring (tracker "None").
    let fraction: Double?
    let heartRate: Int?
    /// Show the LIVE label (connected and streaming).
    let isLive: Bool
    let onPulse: () -> Void

    var body: some View {
        ZStack {
            if let fraction {
                Circle()
                    .stroke(theme.surface2, lineWidth: ThemeSize.ringStroke)
                    .padding(ComponentMetrics.ringInset)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(theme.tracker, style: StrokeStyle(lineWidth: ThemeSize.ringStroke, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(ComponentMetrics.ringInset)
                    .animation(.easeOut(duration: ComponentMetrics.ringAnimationSeconds), value: fraction)
            }
            readout
        }
        .frame(width: ThemeSize.ringSize, height: ThemeSize.ringSize)
        .overlay(alignment: .topTrailing) {
            IconButton(systemImage: "waveform.path.ecg", label: "Open live heart rate graph",
                       tint: theme.heart, action: onPulse)
                .offset(x: ThemeSpace.s1, y: ThemeSpace.s1)
        }
    }

    private var readout: some View {
        VStack(spacing: 0) {
            if isLive {
                Text("LIVE")
                    .textStyle(ThemeType.footnote)
                    .foregroundStyle(theme.accent)
            }
            Text(heartRate.map(String.init) ?? "--")
                .textStyle(ThemeType.displayHero)
                .foregroundStyle(theme.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(ComponentMetrics.displayMinScale)
                .contentTransition(.numericText())
            Text("bpm")
                .textStyle(ThemeType.callout)
                .foregroundStyle(theme.inkMuted)
        }
        .frame(width: ComponentMetrics.ringContentWidth)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(heartRate.map { "\($0) beats per minute" } ?? "No heart rate")
    }
}
