import SwiftUI

/// Administration for admins (docs/DATABASE_API.md): activate or deactivate people. Who is an admin is set in the
/// Supabase dashboard; the app cannot change it.
struct AdministrationView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        List {
            Section {
                ForEach(store.profiles) { profile in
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
        do { try await store.loadPeople() } catch { store.error = error.localizedDescription }
    }
}

/// One person: active state.
private struct PersonView: View {
    @EnvironmentObject var store: Store
    let profileID: UUID
    private var profile: Profile? { store.profiles.first { $0.user_id == profileID } }

    var body: some View {
        Form {
            if let profile {
                Section {
                    Toggle(
                        "Active",
                        isOn: Binding(
                            get: { profile.is_active },
                            set: { active in store.run { try await store.setActive(active, of: profile) } })
                    ).disabled(store.busy || profile.user_id == store.userID)
                        .accessibilityIdentifier("admin.person.active")
                } footer: {
                    Text(
                        profile.user_id == store.userID
                            ? "You cannot deactivate yourself."
                            : "An inactive person can still sign in but sees nothing.")
                }
            }
        }
        .navigationTitle(profile?.display_name ?? "Person")
        .navigationBarTitleDisplayMode(.inline)
    }
}
