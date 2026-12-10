import SwiftUI

/// Chooses the new responsible person among the members of the project. Handing it over always asks first, and
/// says so plainly when you hand over your own responsibility.
struct ResponsiblePicker: View {
    @Environment(AppViewModel.self) var appModel
    @Environment(\.dismiss) private var dismiss
    let scope: AccessScope
    let current: UUID?
    @State private var people: [Profile] = []
    @State private var loaded = false
    @State private var choice: Profile?

    var body: some View {
        List {
            Section {
                ForEach(people) { person in
                    Button {
                        if person.user_id != current { choice = person }
                    } label: {
                        HStack {
                            Text(person.display_name).foregroundStyle(.primary)
                            Spacer()
                            if person.user_id == current {
                                Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityLabel(
                                    "Responsible now")
                            }
                        }
                    }
                }
            } footer: {
                Text(
                    "Everyone the project or one of its houses or rooms is shared with can be responsible.")
            }
        }
        .overlay {
            if loaded && people.count <= 1 {
                ContentUnavailableView(
                    "No Other Members", systemImage: "person.2",
                    description: Text("Share “\(scope.project.name)” with someone, then choose them here."))
            } else if !loaded {
                ProgressView()
            }
        }
        .navigationTitle("Responsible")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .alert(
            "Hand Over “\(scope.name)”?",
            isPresented: Binding(get: { choice != nil }, set: { if !$0 { choice = nil } }),
            presenting: choice
        ) { person in
            Button("Hand Over") {
                appModel.run {
                    try await appModel.setResponsible(person.user_id, of: scope)
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { person in
            Text(
                current == appModel.userID
                    ? "\(person.display_name) becomes responsible. You will no longer be responsible and may lose rights here."
                    : "\(person.display_name) becomes responsible for “\(scope.name)”.")
        }
    }

    private func load() async {
        do {
            people = try await appModel.responsibleCandidates(for: scope)
        } catch { appModel.report(error) }
        loaded = true
    }
}

/// The footer that tells people why controls are there or missing.
enum AccessLevelText {
    /// What the caller may do here and, if not everything, who decides the rest.
    /// Nil when the caller may do everything here, so no footer repeats what the People row already says.
    static func footer(_ level: AccessLevel, scope: String, responsible: String, isMine: Bool) -> String? {
        // One catalog sentence per place ("project", "house", "room"), so other languages can inflect it.
        func sentence(_ english: String) -> String { String(format: english.localized, responsible) }
        switch level {
        case .none: return "You see this \(scope) because something inside it is shared with you.".localized
        case .external: return sentence("You can view this \(scope). Only %@ can change it.")
        case .member:
            return scope == "room"
                ? sentence("You can edit this room, its scan and drawings. Only %@ can delete or share it.")
                : sentence("You can add and edit rooms here. Only %@ can rename, share or delete this \(scope).")
        case .responsible:
            return isMine
                ? nil
                : sentence("%@ is responsible for this \(scope). You manage it as the person responsible above it.")
        case .admin: return nil
        }
    }
}
