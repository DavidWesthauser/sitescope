import SwiftUI

/// One person with access granted exactly here: what they can do, making them responsible, and removing their
/// access. All of it needs level 3 and the network; the server decides (DATABASE_API.md).
private struct PersonAccessView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let scope: AccessScope
    let grant: AccessGrant
    /// Who is responsible for the scope now.
    let responsible: UUID?
    /// Whether the caller may hand over responsibility for this scope.
    let canMakeResponsible: Bool
    @State private var role: AccessRole
    @State private var requestedRole: AccessRole?
    @State private var email = ""
    @State private var problem: String?
    @State private var handingOver = false
    @State private var removing = false

    init(scope: AccessScope, grant: AccessGrant, responsible: UUID?, canMakeResponsible: Bool) {
        self.scope = scope
        self.grant = grant
        self.responsible = responsible
        self.canMakeResponsible = canMakeResponsible
        _role = State(initialValue: grant.role)
    }

    private var name: String { grant.user?.display_name ?? store.name(of: grant.user_id) }
    private var isResponsible: Bool { grant.user_id == responsible }

    var body: some View {
        Form {
            Section {
                Picker("Role", selection: $role) {
                    ForEach(AccessRole.allCases) { Text($0.label.localized).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .disabled(!store.isOnline)
                .accessibilityIdentifier("access.role")
            } header: {
                Text("Can Do")
            } footer: {
                if let problem {
                    Text(problem).foregroundStyle(Color("Warning"))
                } else {
                    Text(role.summary.localized + " " + reach.localized)
                }
            }
            if canMakeResponsible {
                Section {
                    Button("Make Responsible", systemImage: "person.crop.circle.badge.checkmark") { handingOver = true }
                        .disabled(!store.isOnline || isResponsible)
                        .accessibilityIdentifier("access.makeResponsible")
                } footer: {
                    Text(
                        isResponsible
                            ? "\(name) is responsible for “\(scope.name)”."
                            : "The responsible person can rename, share and delete “\(scope.name)”.")
                }
            }
            Section {
                Button("Remove Access", role: .destructive) { removing = true }
                    .disabled(!store.isOnline)
                    .accessibilityIdentifier("access.remove")
                    .confirmationDialog("Remove “\(name)”?", isPresented: $removing, titleVisibility: .visible) {
                        Button("Remove Access", role: .destructive, action: remove)
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("They lose access to “\(scope.name)” unless it is shared with them another way.")
                    }
            } footer: {
                Text(store.isOnline ? "They can be added again later." : "Changing access needs a connection.")
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: role) { _, new in
            guard new != grant.role, requestedRole == nil else { return }
            email = ""
            requestedRole = new
        }
        .alert(
            "Change to “\(requestedRole?.label.localized ?? "")”?",
            isPresented: Binding(get: { requestedRole != nil }, set: { if !$0 { requestedRole = nil } }),
            presenting: requestedRole
        ) { new in
            TextField("Email", text: $email)
                .textContentType(.emailAddress).keyboardType(.emailAddress)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Change") { change(to: new) }.disabled(!email.contains("@"))
            Button("Cancel", role: .cancel) { role = grant.role }
        } message: { _ in
            Text("Enter the email \(name) signs in with. sitescope can’t show other people’s emails.")
        }
        .alert("Make \(name) Responsible?", isPresented: $handingOver) {
            Button("Make Responsible") {
                store.run {
                    try await store.setResponsible(grant.user_id, of: scope)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                responsible == store.userID
                    ? "You will no longer be responsible for “\(scope.name)” and may lose rights here."
                    : "\(name) becomes responsible for “\(scope.name)”.")
        }
    }

    private var reach: String {
        switch scope {
        case .project: return "Includes all houses and rooms of the project."
        case .house: return "Includes all rooms of the house."
        case .room: return "This room only."
        }
    }

    private func change(to new: AccessRole) {
        problem = nil
        let address = email
        Task {
            do {
                try await store.changeRole(of: grant, to: new, on: scope, confirmingEmail: address)
            } catch {
                role = grant.role
                problem = error.localizedDescription
            }
        }
    }

    private func remove() {
        store.run {
            try await store.revoke(grant)
            dismiss()
        }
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
                        ForEach(AccessRole.allCases) { Text($0.label.localized).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Role")
                } footer: {
                    Text(role.summary.localized)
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

/// The People section of a project, house or room: who is responsible ("You" when it is the caller), with a way to
/// hand it over where allowed (a project by an admin, a house by the project's responsible person, a room by the
/// house's), and everyone it is shared with here and what they can do. Tapping a person changes their role, makes
/// them responsible or removes their access. Add People in the navigation bar adds people. Changes need the network.
struct PeopleSection: View {
    @EnvironmentObject var store: Store
    let scope: AccessScope
    let current: UUID?
    let canChange: Bool
    let canShare: Bool
    let level: AccessLevel
    let kind: String
    @State private var grants: [AccessGrant] = []

    var body: some View {
        Section {
            if canChange {
                NavigationLink {
                    ResponsiblePicker(scope: scope, current: current)
                } label: {
                    responsibleRow
                }
                .disabled(!store.isOnline)
                .accessibilityIdentifier("responsible.change")
            } else {
                responsibleRow
            }
            if canShare && store.isOnline {
                ForEach(grants) { grant in
                    NavigationLink {
                        PersonAccessView(
                            scope: scope, grant: grant, responsible: current, canMakeResponsible: canChange)
                    } label: {
                        LabeledContent {
                            Text(grant.role.label.localized)
                        } label: {
                            Label(grant.user?.display_name ?? store.name(of: grant.user_id), systemImage: "person")
                        }
                    }
                    .accessibilityIdentifier("access.person")
                }
            }
        } header: {
            Text("People")
        } footer: {
            if let footer { Text(footer.localized) }
        }
    }

    /// Also loads the people: a modifier on the Section would run once for each of its parts.
    private var responsibleRow: some View {
        LabeledContent {
            Text(store.shownName(of: current))
        } label: {
            Label("Responsible", systemImage: "person.crop.circle")
        }
        .task(id: [store.isOnline ? 1 : 0, store.accessVersion]) { await load() }
    }

    private var footer: String? {
        if (canChange || canShare) && !store.isOnline {
            return "Sharing and the responsible person can be changed when you’re online."
        }
        if canShare && grants.isEmpty { return "Not shared with anyone here yet. Use Add People to add someone." }
        return AccessLevelText.footer(
            level, scope: kind, responsible: store.name(of: current), isMine: current == store.userID)
    }

    private func load() async {
        guard canShare, store.isOnline else { return }
        do {
            grants = try await store.grants(on: scope)
        } catch { store.error = error.localizedDescription }
    }
}

extension View {
    /// Add People (person-plus symbol) at the trailing end of the navigation bar; it adds a person by email.
    /// Sharing applies to the whole item on screen, so it is not a row. Hidden without the right to share.
    func shareButton(_ scope: AccessScope, canShare: Bool, kind: String) -> some View {
        modifier(ShareButton(scope: scope, canShare: canShare, kind: kind))
    }
}

private struct ShareButton: ViewModifier {
    @EnvironmentObject var store: Store
    let scope: AccessScope
    let canShare: Bool
    let kind: String
    @State private var adding = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                if canShare {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Add People", systemImage: "person.badge.plus") { adding = true }
                            .disabled(!store.isOnline)
                            .accessibilityHint(
                                store.isOnline ? "Adds a person by email" : "Sharing needs a connection."
                            )
                            .accessibilityIdentifier("\(kind).share")
                    }
                }
            }
            .sheet(isPresented: $adding) {
                AddPersonView(scope: scope).presentationDetents([.medium, .large])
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
