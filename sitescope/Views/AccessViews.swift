import SwiftUI

/// Who has access to a project, house or room, granted exactly here. Adding and revoking need level 3 and the
/// network; the server decides (DATABASE_API.md). Access on a project or house covers everything inside it.
struct AccessView: View {
    @EnvironmentObject var store: Store
    let scope: AccessScope
    @State private var grants: [AccessGrant] = []
    @State private var loaded = false
    @State private var adding = false
    @State private var revoking: AccessGrant?

    var body: some View {
        List {
            Section {
                ForEach(grants) { grant in
                    LabeledContent(grant.user?.display_name ?? store.name(of: grant.user_id), value: grant.role.label)
                        .swipeActions {
                            Button("Remove Access", systemImage: "person.badge.minus", role: .destructive) {
                                revoking = grant
                            }
                        }
                        .contextMenu {
                            Button("Remove Access", systemImage: "person.badge.minus", role: .destructive) {
                                revoking = grant
                            }
                        }
                }
            } header: {
                if !grants.isEmpty { Text("People") }
            } footer: {
                Text(footer)
            }
        }
        .overlay {
            if !store.isOnline {
                ContentUnavailableView(
                    "You’re Offline", systemImage: "wifi.slash",
                    description: Text("Sharing needs a connection. Your other changes are saved on this iPhone."))
            } else if loaded && grants.isEmpty {
                ContentUnavailableView {
                    Label("Not Shared", systemImage: "person.2")
                } description: {
                    Text("Add people by the email they signed up with.")
                } actions: {
                    Button("Add Person") { adding = true }.buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle("Shared With")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Person", systemImage: "person.badge.plus") { adding = true }
                    .disabled(!store.isOnline).accessibilityIdentifier("access.add")
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $adding, onDismiss: { Task { await load() } }) {
            AddPersonView(scope: scope).presentationDetents([.medium, .large])
        }
        .alert(
            "Remove “\(revoking?.user?.display_name ?? "this person")”?",
            isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }),
            presenting: revoking
        ) { grant in
            Button("Remove Access", role: .destructive) {
                store.run {
                    try await store.revoke(grant)
                    await load()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("They lose access to “\(scope.name)” unless it is shared with them another way.")
        }
    }

    private var footer: String {
        switch scope {
        case .project:
            return
                "Access to the project includes all its houses and rooms, also ones added later. To change someone’s role, remove them and add them again."
        case .house: return "Access to the house includes all its rooms, also ones added later."
        case .room: return "Access to this room only."
        }
    }
    private func load() async {
        guard store.isOnline else { return }
        do {
            grants = try await store.grants(on: scope)
            loaded = true
        } catch { store.error = error.localizedDescription }
    }
}

/// Adds a person by email with a role. Granting again changes the role. Errors show inside the sheet, because an
/// alert from the app's root cannot appear over it.
struct AddPersonView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let scope: AccessScope
    @State private var email = ""
    @State private var role = AccessRole.external
    @State private var adding = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Email", text: $email)
                        .textContentType(.emailAddress).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("access.email")
                } footer: {
                    if let problem {
                        Text(problem).foregroundStyle(Color("Warning"))
                    } else {
                        Text("They need a sitescope account with this email.")
                    }
                }
                Section {
                    Picker("Role", selection: $role) {
                        ForEach(AccessRole.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Role")
                } footer: {
                    Text(role.summary)
                }
            }
            .navigationTitle("Add Person")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if adding {
                        ProgressView()
                    } else {
                        Button("Add") { add() }
                            .disabled(!email.contains("@"))
                            .accessibilityIdentifier("access.grant")
                    }
                }
            }
        }
    }
    private func add() {
        adding = true
        problem = nil
        Task {
            defer { adding = false }
            do {
                try await store.grant(role, on: scope, toEmail: email)
                dismiss()
            } catch { problem = error.localizedDescription }
        }
    }
}

/// The People section of a project, house or room: who is responsible ("You" when it is the caller) and, where
/// allowed, the way to hand it over (a project by an admin, a house by the project's responsible person, a room by
/// the house's). The footer appears only when it explains something: missing rights, or that it needs a connection.
struct PeopleSection: View {
    @EnvironmentObject var store: Store
    let scope: AccessScope
    let current: UUID?
    let canChange: Bool
    let level: AccessLevel
    let kind: String

    var body: some View {
        Section {
            if canChange {
                NavigationLink {
                    ResponsiblePicker(scope: scope, current: current)
                } label: {
                    row
                }
                .disabled(!store.isOnline)
                .accessibilityIdentifier("responsible.change")
            } else {
                row
            }
        } header: {
            Text("People")
        } footer: {
            if canChange && !store.isOnline {
                Text("The responsible person can be changed when you’re online.")
            } else if let text = AccessLevelText.footer(
                level, scope: kind, responsible: store.name(of: current), isMine: current == store.userID)
            {
                Text(text)
            }
        }
    }

    private var row: some View {
        LabeledContent {
            Text(store.shownName(of: current))
        } label: {
            Label("Responsible", systemImage: "person.crop.circle")
        }
    }
}

extension View {
    /// Share as an icon button at the trailing end of the navigation bar: sharing applies to the whole screen's
    /// item, so it does not sit among its rows. Hidden without the right to share; disabled offline.
    func shareButton(_ scope: AccessScope, canShare: Bool, kind: String) -> some View {
        modifier(ShareButton(scope: scope, canShare: canShare, kind: kind))
    }
}

private struct ShareButton: ViewModifier {
    @EnvironmentObject var store: Store
    let scope: AccessScope
    let canShare: Bool
    let kind: String

    func body(content: Content) -> some View {
        content.toolbar {
            if canShare {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        AccessView(scope: scope)
                    } label: {
                        Label("Share", systemImage: "person.crop.circle.badge.plus")
                    }
                    .disabled(!store.isOnline)
                    .accessibilityHint(store.isOnline ? "Shows who has access" : "Sharing needs a connection.")
                    .accessibilityIdentifier("\(kind).share")
                }
            }
        }
    }
}

/// Chooses the new responsible person among the members of the project. Handing it over always asks first, and
/// says so plainly when you hand over your own responsibility.
struct ResponsiblePicker: View {
    @EnvironmentObject var store: Store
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
                store.run {
                    try await store.setResponsible(person.user_id, of: scope)
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { person in
            Text(
                current == store.userID
                    ? "\(person.display_name) becomes responsible. You will no longer be responsible and may lose rights here."
                    : "\(person.display_name) becomes responsible for “\(scope.name)”.")
        }
    }

    private func load() async {
        do {
            people = try await store.responsibleCandidates(for: scope)
        } catch { store.error = error.localizedDescription }
        loaded = true
    }
}

/// The footer that tells people why controls are there or missing.
enum AccessLevelText {
    /// What the caller may do here and, if not everything, who decides the rest.
    /// Nil when the caller may do everything here, so no footer repeats what the People row already says.
    static func footer(_ level: AccessLevel, scope: String, responsible: String, isMine: Bool) -> String? {
        switch level {
        case .none: return "You see this \(scope) because something inside it is shared with you."
        case .external: return "You can view this \(scope). Only \(responsible) can change it."
        case .member:
            return scope == "room"
                ? "You can edit this room, its scan and drawings. Only \(responsible) can delete or share it."
                : "You can add and edit rooms here. Only \(responsible) can rename, share or delete this \(scope)."
        case .responsible:
            return isMine
                ? nil
                : "\(responsible) is responsible for this \(scope). You manage it as the person responsible above it."
        case .admin: return nil
        }
    }
}
