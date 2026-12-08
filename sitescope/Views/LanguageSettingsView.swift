import SwiftUI

/// The languages sitescope speaks and the one in use, with the way to change it in Settings (Apple's per-app
/// language). All state comes from `LanguageSettingsModel`.
struct LanguageSettingsView: View {
    @State private var model = LanguageSettingsModel()

    var body: some View {
        Form {
            Section {
                ForEach(model.languages) { language in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: language.nativeName)
                            if let name = model.localizedName(of: language) {
                                Text(verbatim: name).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if language == model.current {
                            Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(language == model.current ? .isSelected : [])
                }
            } header: {
                Text("App Language")
            } footer: {
                Text(
                    "sitescope uses the language set for it in Settings, or your iPhone’s language. Changing it restarts the app; nothing is lost."
                )
            }
            if model.canChange {
                Section {
                    Button("Change in Settings", systemImage: "gear") { model.openSettings() }
                        .accessibilityIdentifier("language.openSettings")
                }
            }
        }
        .navigationTitle("Language")
    }
}

#Preview {
    NavigationStack { LanguageSettingsView() }
}
