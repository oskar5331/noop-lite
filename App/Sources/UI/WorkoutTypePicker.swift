import SwiftUI

/// Pushed from the setup sheet: recent types as chips, then every type A-Z. A tap picks and goes back.
struct WorkoutTypePicker: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: String?
    @State private var query = ""
    @State private var recents = WorkoutRecents.recent(UserDefaults.standard)

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    private var sections: [WorkoutTypeSections.Section] {
        WorkoutTypeSections.sections(WorkoutCatalog.matching(query).map(\.name))
    }

    var body: some View {
        List {
            if !isSearching && !recents.isEmpty { recentSection }
            ForEach(sections, id: \.letter) { section in
                Section {
                    ForEach(section.names, id: \.self) { typeRow($0) }
                } header: {
                    GroupHeader(section.letter)
                }
                .groupedRows()
            }
        }
        .groupedList()
        .navigationTitle("Activity")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Search workout types")
    }

    private var recentSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: ThemeSpace.s2) {
                    ForEach(recents, id: \.self) { chip($0) }
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        } header: {
            GroupHeader("Recent")
        }
    }

    private func chip(_ name: String) -> some View {
        Button { pick(name) } label: {
            Text(name)
                .textStyle(ThemeType.callout)
                .foregroundStyle(theme.ink)
                .padding(.horizontal, ThemeSpace.s3)
                .frame(minHeight: ThemeSize.touchMin)
                .background(theme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func typeRow(_ name: String) -> some View {
        Button { pick(name) } label: {
            HStack {
                Text(name).foregroundStyle(theme.ink)
                Spacer(minLength: ThemeSpace.s2)
                if name == selection {
                    Image(systemName: "checkmark").foregroundStyle(theme.accent)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(name == selection ? .isSelected : [])
    }

    private func pick(_ name: String) {
        selection = name
        dismiss()
    }
}
