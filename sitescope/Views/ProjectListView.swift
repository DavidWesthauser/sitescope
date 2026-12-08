import SwiftUI

/// The projects the signed-in user is part of. Empty until they create one or someone shares one with them.
/// The root of the navigation: project → house → room. Readable offline; creating a project needs a connection.
struct ProjectListView: View {
    @Environment(AppViewModel.self) var appModel
    @State private var path: [Route] = []
    @State private var query = ""
    @State private var creating = false

    private var shown: [Project] {
        query.isEmpty ? appModel.projects : appModel.projects.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var searching: Bool { !trimmedQuery.isEmpty }

    /// Creates the searched name directly; the name rules are the same as for New Project.
    private func creatingFromSearch() {
        let name = trimmedQuery
        appModel.run {
            try await appModel.createProject(name: name)
            query = ""
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                // While searching, only results: sync notices would sit under the empty-search message.
                if !searching { SyncNoticesSection() }
                ForEach(shown) { project in
                    NavigationLink(value: Route.project(project.id)) {
                        RecordRow(
                            title: project.name,
                            subtitle: String(
                                format: "Responsible: %@".localized, appModel.shownName(of: project.responsible_id)),
                            systemImage: "building.2", state: .synced, scope: .project(project))
                    }
                }
                if searching
                    && !appModel.projects.contains(where: {
                        $0.name.caseInsensitiveCompare(trimmedQuery) == .orderedSame
                    })
                {
                    Section {
                        Button {
                            creatingFromSearch()
                        } label: {
                            Label("Create Project “\(trimmedQuery)”", systemImage: "plus.circle.fill")
                        }
                        .disabled(!appModel.isOnline)
                        .accessibilityIdentifier("projects.createFromSearch")
                    } footer: {
                        if shown.isEmpty {
                            Text(
                                appModel.isOnline
                                    ? "No project matches “\(trimmedQuery)”."
                                    : "No project matches “\(trimmedQuery)”. Creating a project needs a connection.")
                        }
                    }
                }
                if !searching { SyncStatusSection() }
            }
            .overlay {
                if appModel.projects.isEmpty && !searching {
                    ContentUnavailableView {
                        Label("No Projects", systemImage: "building.2")
                    } description: {
                        Text("Create a project, or wait until someone shares one with you.")
                    } actions: {
                        Button("New Project") { creating = true }.buttonStyle(.borderedProminent)
                            .disabled(!appModel.isOnline)
                    }
                }
            }
            .navigationTitle("Projects")
            .searchable(text: $query, prompt: "Search Projects")
            .refreshable { await appModel.refresh() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink(value: Route.settings) {
                        Label("Settings", systemImage: "gearshape")
                    }.accessibilityIdentifier("settings.open")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("New Project", systemImage: "plus") { creating = true }
                        .disabled(!appModel.isOnline)
                        .accessibilityIdentifier("projects.new")
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .project(let id): ProjectView(projectID: id)
                case .house(let id): HouseView(houseID: id)
                case .room(let id): RoomView(roomID: id)
                case .settings: SettingsView()
                case .language: LanguageSettingsView()
                }
            }
            // After a language change the whole app is redrawn; this brings the Language screen back.
            .onAppear {
                if LanguageOverride.takeReopenRequest() { path = [.settings, .language] }
            }
            .namePrompt("New Project", placeholder: "Project Name", isPresented: $creating) { name in
                appModel.run {
                    try await appModel.createProject(name: name)
                    query = ""
                }
            }
        }
    }
}
