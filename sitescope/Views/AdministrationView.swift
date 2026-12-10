import SwiftUI

/// Administration for admins (docs/DATABASE_API.md): activate or deactivate people. Who is an admin is set in the
/// Supabase dashboard; the app cannot change it.
struct AdministrationView: View {
    @Environment(AppViewModel.self) var appModel

    var body: some View {
        List {
            Section {
                ForEach(appModel.profiles) { profile in
                    NavigationLink {
                        PersonView(profileID: profile.user_id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(profile.display_name)
                            if !profile.is_active {
                                Text("Inactive").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("People")
            } footer: {
                Text("Inactive people keep their data but lose all access. Nobody is deleted.")
            }
        }
        .navigationTitle("Administration")
        .task { await reload() }
        .refreshable { await reload() }
    }

    private func reload() async {
        do { try await appModel.loadPeople() } catch { appModel.report(error) }
    }
}

/// One person: active state.
private struct PersonView: View {
    @Environment(AppViewModel.self) var appModel
    let profileID: UUID
    private var profile: Profile? { appModel.profiles.first { $0.user_id == profileID } }

    var body: some View {
        Form {
            if let profile {
                Section {
                    Toggle(
                        "Active",
                        isOn: Binding(
                            get: { profile.is_active },
                            set: { active in appModel.run { try await appModel.setActive(active, of: profile) } })
                    ).disabled(appModel.busy || profile.user_id == appModel.userID)
                        .accessibilityIdentifier("admin.person.active")
                } footer: {
                    Text(
                        profile.user_id == appModel.userID
                            ? "You cannot deactivate yourself."
                            : "An inactive person can still sign in but sees nothing.")
                }
            }
        }
        .navigationTitle(profile?.display_name ?? "Person")
        .navigationBarTitleDisplayMode(.inline)
    }
}
