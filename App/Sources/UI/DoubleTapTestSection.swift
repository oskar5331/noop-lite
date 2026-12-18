import SwiftUI

/// Strap test → Double-tap test. While on, each double-tap posts a local notification and logs how late
/// the phone heard about it (see `DoubleTapTest`).
struct DoubleTapTestSection: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @ObservedObject var test: DoubleTapTest

    var body: some View {
        Section {
            Toggle("Double-tap test", isOn: Binding(get: { test.isOn }, set: { model.setDoubleTapTest($0) }))
            if test.summary.count > 0 {
                Text(test.summary.summaryLine)
                    .textStyle(ThemeType.footnote.regular)
                    .foregroundStyle(theme.inkMuted)
                Button("Reset") { model.resetDoubleTapTest() }
            }
        } header: {
            GroupHeader("Double-tap delay")
        } footer: {
            GroupFooter("Each tap posts a notification. Leave the phone locked to time the wake-up path.")
        }
        .groupedRows()
    }
}
