import SwiftUI

/// The projects the signed-in user is part of. Empty until they create one or someone shares one with them.
/// The root of the navigation: project → house → room. Readable offline; creating a project needs a connection.
struct ProjectListView: View {
    @EnvironmentObject var store: Store
    @State private var path: [Route] = []
    @State private var query = ""
    @State private var creating = false

    private var shown: [Project] {
        query.isEmpty ? store.projects : store.projects.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                SyncNoticesSection()
                ForEach(shown) { project in
                    NavigationLink(value: Route.project(project.id)) {
                        RecordRow(
                            title: project.name,
                            subtitle: "Responsible: \(store.shownName(of: project.responsible_id))",
                            systemImage: "building.2", state: .synced)
                    }
                }
                SyncStatusSection()
            }
            .overlay {
                if store.projects.isEmpty {
                    ContentUnavailableView {
                        Label("No Projects", systemImage: "building.2")
                    } description: {
                        Text("Create a project, or wait until someone shares one with you.")
                    } actions: {
                        Button("New Project") { creating = true }.buttonStyle(.borderedProminent)
                            .disabled(!store.isOnline)
                    }
                } else if shown.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle("Projects")
            .searchable(text: $query, prompt: "Search Projects")
            .refreshable { await store.refresh() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }.accessibilityIdentifier("settings.open")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("New Project", systemImage: "plus") { creating = true }
                        .disabled(!store.isOnline)
                        .accessibilityIdentifier("projects.new")
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .project(let id): ProjectView(projectID: id)
                case .house(let id): HouseView(houseID: id)
                case .room(let id): RoomView(roomID: id)
                }
            }
            .namePrompt("New Project", placeholder: "Project Name", isPresented: $creating) { name in
                store.run {
                    try await store.createProject(name: name)
                    query = ""
                }
            }
        }
    }
}
