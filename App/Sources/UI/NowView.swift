import SwiftUI

/// Now: live heart rate inside the tracker ring, strap state on top, Wear and Synced tiles below.
struct NowView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    @EnvironmentObject private var repo: Repository
    let onSettings: () -> Void
    let onLive: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(onSettings: onSettings) { statusLine }
            Spacer(minLength: 12)
            VStack(spacing: 24) {
                ring
                if let caption = ringState.caption {
                    Text(caption)
                        .font(.system(size: 15))
                        .foregroundStyle(Glance.secondary)
                        .monospacedDigit()
                }
                tiles
            }
            .padding(.horizontal, 20)
            Spacer(minLength: 12)
        }
        .task { await repo.refreshCoverage() }
    }

    // MARK: Header

    private var statusLine: some View {
        HStack(spacing: 8) {
            StatusDot(color: live.connectionStatusIsActive ? Glance.accent
                      : (live.connectionStatusIsIdle ? Glance.warning : Glance.muted))
            Text("WHOOP 5.0 · \(GlanceText.link(connected: live.connected, encryptedBond: live.encryptedBond))")
            if let pct = live.batteryPct {
                Text("·").foregroundStyle(Glance.muted)
                Image(systemName: live.charging == true ? "battery.100percent.bolt" : batterySymbol(pct))
                    .font(.system(size: 13))
                Text("\(Int(pct.rounded()))%").monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func batterySymbol(_ pct: Double) -> String {
        switch pct {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    // MARK: Ring

    private var ringState: (fraction: Double, caption: String?) {
        RingProgress.ring(for: model.ringTracker, steps: repo.stepsToday, stepGoal: model.stepGoal,
                          batteryPct: live.batteryPct, coveragePct: repo.todayCoverage?.percent)
    }

    private var ring: some View {
        ZStack {
            if model.ringTracker != .none {
                Circle()
                    .stroke(Glance.track, lineWidth: 10)
                    .padding(17)
                Circle()
                    .trim(from: 0, to: ringState.fraction)
                    .stroke(Glance.ring, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(17)
                    .animation(.easeOut(duration: 0.4), value: ringState.fraction)
            }
            VStack(spacing: 0) {
                if live.connected && live.heartRate != nil {
                    Label("LIVE", systemImage: "heart")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Glance.accent)
                        .labelStyle(.titleAndIcon)
                }
                Text(live.heartRate.map(String.init) ?? "--")
                    .font(.system(size: 120, weight: .bold))
                    .tracking(-6)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                Text("bpm")
                    .font(.system(size: 18))
                    .foregroundStyle(Glance.secondary)
            }
            .frame(width: 220)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(live.heartRate.map { "\($0) beats per minute" } ?? "No heart rate")
        }
        .frame(width: 300, height: 300)
        .overlay(alignment: .topTrailing) {
            CircleIconButton(systemImage: "waveform.path.ecg", label: "Open live heart rate graph",
                             tint: Glance.pulse, action: onLive)
                .offset(x: 4, y: 4)
        }
    }

    // MARK: Tiles

    private var tiles: some View {
        HStack(spacing: 10) {
            ValueTile(label: "Wear", value: live.connected ? (live.worn ? "On wrist" : "Off wrist") : "--")
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                ValueTile(label: "Synced", value: GlanceText.ago(live.lastSyncedAt, now: ctx.date))
            }
        }
    }
}
