import SwiftUI

/// What the hero shows for the next alarm.
struct AlarmHeroContent: Equatable {
    let time: String
    let day: String
    let countdown: String
    let isOneOff: Bool
    /// False while a member already holds a skip that is still ahead.
    let canSkip: Bool
}

/// "Next alarm", the big time with Skip (Power for a one-off) and Edit beside it, then "day · countdown".
struct AlarmHero: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let content: AlarmHeroContent?
    /// The look used the next time the time changes (picked ahead, so the outgoing view already carries it).
    let transition: AlarmHeroTransition
    let onTapTime: () -> Void
    let onSkip: () -> Void
    let onEdit: () -> Void

    var body: some View {
        VStack(spacing: ThemeSpace.s2) {
            Text("Next alarm").textStyle(ThemeType.overline).foregroundStyle(theme.inkMuted)
            if let content {
                filled(content)
            } else {
                Text("No alarm")
                    .textStyle(ThemeType.metric)
                    .foregroundStyle(theme.inkMuted)
                    .padding(.vertical, ThemeSpace.s6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, ThemeSpace.s5)
    }

    private func filled(_ content: AlarmHeroContent) -> some View {
        VStack(spacing: ThemeSpace.s2) {
            HStack(spacing: ThemeSpace.s3) {
                Button(action: onTapTime) { time(content.time) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next alarm \(content.time)")
                    .accessibilityHint("Shows it in the list")
                VStack(spacing: ThemeSpace.s3) {
                    IconButton(systemImage: content.isOneOff ? "power" : "forward.end",
                               label: content.isOneOff ? "Turn off" : "Skip next", action: onSkip)
                        .disabled(!content.canSkip)
                        .opacity(content.canSkip ? 1 : ComponentMetrics.disabledOpacity)
                    IconButton(systemImage: "pencil", label: "Edit alarm", action: onEdit)
                }
            }
            // One line, as on the mockup: "Today · in 4 min".
            Text("\(Text(content.day).foregroundStyle(theme.ink)) · \(content.countdown)")
                .textStyle(ThemeType.callout)
                .foregroundStyle(theme.inkMuted)
                .lineLimit(1)
        }
    }

    private func time(_ text: String) -> some View {
        ZStack { timeLabel(text) }
            .frame(maxWidth: .infinity)
            .clipped()
            .animation(reduceMotion ? nil : .easeInOut(duration: AlarmListTiming.heroTransitionSeconds), value: text)
    }

    @ViewBuilder private func timeLabel(_ text: String) -> some View {
        let label = Text(text)
            .textStyle(ThemeType.displayTime)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(ComponentMetrics.displayMinScale)
        if transition == .digitRoll {
            label.contentTransition(.numericText())
        } else {
            label.id(text).transition(transition.asTransition)
        }
    }
}

private extension AlarmHeroTransition {
    var asTransition: AnyTransition {
        switch self {
        case .slideUp:
            return .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                               removal: .move(edge: .top).combined(with: .opacity))
        case .blurCrossfade:
            return .modifier(active: BlurFade(radius: ComponentMetrics.heroBlurRadius, opacity: 0),
                             identity: BlurFade(radius: 0, opacity: 1))
        case .flip:
            return .modifier(active: Flip(degrees: ComponentMetrics.heroFlipDegrees, opacity: 0),
                             identity: Flip(degrees: 0, opacity: 1))
        case .zoom:
            return .scale(scale: ComponentMetrics.heroZoomScale).combined(with: .opacity)
        case .digitRoll:
            return .opacity
        }
    }
}

private struct BlurFade: ViewModifier {
    let radius: CGFloat
    let opacity: Double
    func body(content: Content) -> some View { content.blur(radius: radius).opacity(opacity) }
}

private struct Flip: ViewModifier {
    let degrees: Double
    let opacity: Double
    func body(content: Content) -> some View {
        content.rotation3DEffect(.degrees(degrees), axis: ComponentMetrics.heroFlipAxis).opacity(opacity)
    }
}
