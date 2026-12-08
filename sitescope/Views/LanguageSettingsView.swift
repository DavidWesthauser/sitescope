import SwiftUI

/// Choose the app's language, or follow the iPhone. The choice applies at once. All state and actions are in
/// `LanguageSettingsModel`; this view only shows them.
struct LanguageSettingsView: View {
    @State private var model = LanguageSettingsModel()

    var body: some View {
        Form {
            Section {
                row(
                    title: Text("iPhone Language"),
                    subtitle: model.selection == nil ? model.current.map { Text(verbatim: $0.nativeName) } : nil,
                    selected: model.selection == nil
                ) { model.select(nil) }
                .accessibilityIdentifier("language.system")
                ForEach(model.languages) { language in
                    row(
                        title: Text(verbatim: language.nativeName),
                        subtitle: model.localizedName(of: language).map { Text(verbatim: $0) },
                        selected: model.selection == language.code
                    ) { model.select(language.code) }
                    .accessibilityIdentifier("language.\(language.code)")
                }
            } footer: {
                Text("The app switches right away. Dates and system texts follow the next time sitescope opens.")
            }
        }
        .navigationTitle("Language")
    }

    private func row(title: Text, subtitle: Text?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    title.foregroundStyle(.primary)
                    if let subtitle { subtitle.font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold) }
            }
            .contentShape(Rectangle())
            .frame(minHeight: 44)
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#Preview {
    NavigationStack { LanguageSettingsView() }
}
