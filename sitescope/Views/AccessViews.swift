import SwiftUI

/// One person with access granted exactly here: what they can do, making them responsible, and removing their
/// access. All of it needs level 3 and the network; the server decides (DATABASE_API.md).
private struct PersonAccessView: View {
    @Environment(AppViewModel.self) var appModel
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

    private var name: String { grant.user?.display_name ?? appModel.name(of: grant.user_id) }
    private var isResponsible: Bool { grant.user_id == responsible }

    var body: some View {
        Form {
            Section {
                Picker("Role", selection: $role) {
                    ForEach(AccessRole.allCases) { Text($0.label.localized).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .disabled(!appModel.isOnline)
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
                        .disabled(!appModel.isOnline || isResponsible)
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
                    .disabled(!appModel.isOnline)
                    .accessibilityIdentifier("access.remove")
                    .confirmationDialog("Remove “\(name)”?", isPresented: $removing, titleVisibility: .visible) {
                        Button("Remove Access", role: .destructive, action: remove)
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("They lose access to “\(scope.name)” unless it is shared with them another way.")
                    }
            } footer: {
                if !appModel.isOnline { Text("Changing access needs a connection.") }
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
                appModel.run {
                    try await appModel.setResponsible(grant.user_id, of: scope)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                responsible == appModel.userID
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
                try await appModel.changeRole(of: grant, to: new, on: scope, confirmingEmail: address)
            } catch {
                role = grant.role
                problem = error.localizedDescription
            }
        }
    }

    private func remove() {
        appModel.run {
            try await appModel.revoke(grant)
            dismiss()
        }
    }
}

/// Adds a person by email with a role. Granting again changes the role. Errors show inside the sheet, because an
/// alert from the app's root cannot appear over it.
struct AddPersonView: View {
    @Environment(AppViewModel.self) var appModel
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
                try await appModel.grant(role, on: scope, toEmail: email)
                dismiss()
            } catch { problem = error.localizedDescription }
        }
    }
}

/// The People section of a project, house or room: everyone it is shared with here and what they can do, the
/// responsible person first, and Add People as the last row, as Add House and Add Room are in their lists. Tapping a
/// person changes their role, makes them responsible or removes their access; tapping the responsible person hands
/// it over where allowed (a project by an admin, a house by the project's responsible person, a room by the
/// house's). Changes need the network.
struct PeopleSection: View {
    @Environment(AppViewModel.self) var appModel
    let scope: AccessScope
    let current: UUID?
    let canChange: Bool
    let canShare: Bool
    let level: AccessLevel
    let kind: String
    @State private var grants: [AccessGrant] = []
    @State private var adding = false

    var body: some View {
        Section {
            if canChange {
                NavigationLink {
                    ResponsiblePicker(scope: scope, current: current)
                } label: {
                    responsibleRow
                }
                .disabled(!appModel.isOnline)
                .accessibilityIdentifier("responsible.change")
            } else {
                responsibleRow
            }
            if canShare && appModel.isOnline {
                ForEach(grants) { grant in
                    NavigationLink {
                        PersonAccessView(
                            scope: scope, grant: grant, responsible: current, canMakeResponsible: canChange)
                    } label: {
                        PersonRow(
                            name: grant.user?.display_name ?? appModel.name(of: grant.user_id),
                            isMe: grant.user_id == appModel.userID, role: grant.role.label)
                    }
                    .accessibilityIdentifier("access.person")
                }
            }
            if canShare {
                Button("Add People", systemImage: "person.badge.plus") { adding = true }
                    .disabled(!appModel.isOnline)
                    .accessibilityHint(appModel.isOnline ? "Adds a person by email" : "Sharing needs a connection.")
                    .accessibilityIdentifier("\(kind).share")
                    .sheet(isPresented: $adding) {
                        AddPersonView(scope: scope).presentationDetents([.medium, .large])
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
        PersonRow(name: appModel.name(of: current), isMe: current == appModel.userID, role: "Responsible")
            .task(id: [appModel.isOnline ? 1 : 0, appModel.accessVersion]) { await load() }
    }

    private var footer: String? {
        if (canChange || canShare) && !appModel.isOnline {
            return "Sharing and the responsible person can be changed when you’re online."
        }
        return AccessLevelText.footer(
            level, scope: kind, responsible: appModel.name(of: current), isMine: current == appModel.userID)
    }

    private func load() async {
        guard canShare, appModel.isOnline else { return }
        do {
            grants = try await appModel.grants(on: scope)
        } catch { appModel.report(error) }
    }
}

/// A person in a list: their initial in a circle, their name ("You" for the signed-in user) and what they may do.
private struct PersonRow: View {
    let name: String
    let isMe: Bool
    let role: String
    @ScaledMetric(relativeTo: .body) private var avatarSize: CGFloat = 30

    var body: some View {
        LabeledContent {
            Text(role.localized)
        } label: {
            Label {
                Text(verbatim: isMe ? "You".localized : name)
                    // Separators start at the name, as in the other lists, not at the letter in the circle.
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            } icon: {
                CommentAvatar(name: name, size: avatarSize)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
