import SwiftUI

/// Monospace log of raw strap events. code-bg and code-ink are dark in both themes so the log reads
/// as a terminal.
struct EventLog: View {
    @Environment(\.theme) private var theme
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: ThemeType.log.lineHeight - ThemeType.log.size) {
            if lines.isEmpty {
                Text("--")
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .textStyle(ThemeType.log)
        .foregroundStyle(theme.codeInk)
        .textSelection(.enabled)
        .padding(.vertical, ThemeSpace.s3)
        .padding(.horizontal, ThemeSpace.s3 + ThemeSpace.s1 / 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.codeBg, in: RoundedRectangle(cornerRadius: ThemeRadius.lg, style: .continuous))
    }
}
