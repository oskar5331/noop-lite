import SwiftUI

/// Connection state, live heart rate, battery, wear state, last sync and "Sync now".
struct NowView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Circle()
                            .fill(live.connectionStatusIsActive ? Color.green
                                  : (live.connectionStatusIsIdle ? Color.orange : Color.secondary))
                            .frame(width: 10, height: 10)
                        Text(live.connectionStatusLabel)
                        Spacer()
                        if live.backfilling { ProgressView() }
                    }
                    if let hint = live.pairingHint {
                        Text(hint).font(.footnote).foregroundStyle(.orange)
                    }
                    if let err = live.lastSyncError {
                        Text(err).font(.footnote).foregroundStyle(.red)
                    }
                }

                Section("Heart rate") {
                    HStack(alignment: .firstTextBaseline) {
                        Text(live.heartRate.map(String.init) ?? "--")
                            .font(.system(size: 56, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text("bpm").foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }

                Section("Strap") {
                    LabeledContent("Battery", value: batteryText)
                    LabeledContent("Worn", value: live.connected ? (live.worn ? "On wrist" : "Off wrist") : "--")
                    LabeledContent("Last sync", value: lastSyncText)
                    if let fw = live.strapFirmware { LabeledContent("Firmware", value: fw) }
                }

                Section {
                    Button {
                        model.syncNow()
                    } label: {
                        Label(live.backfilling ? "Syncing…" : "Sync now", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(!live.connected || live.backfilling)
                    if !live.connected {
                        Button {
                            model.scan()
                        } label: {
                            Label("Connect", systemImage: "antenna.radiowaves.left.and.right")
                        }
                    }
                }
            }
            .navigationTitle("Now")
            .onAppear { model.ble.startRealtime() }
            .onDisappear { model.ble.stopRealtime() }
        }
    }

    private var batteryText: String {
        guard let pct = live.batteryPct else { return "--" }
        let charging = live.charging == true ? " · charging" : ""
        return "\(Int(pct.rounded()))%\(charging)"
    }

    private var lastSyncText: String {
        guard let t = live.lastSyncedAt else { return "Never" }
        let d = Date(timeIntervalSince1970: t)
        return d.formatted(.relative(presentation: .named))
    }
}
