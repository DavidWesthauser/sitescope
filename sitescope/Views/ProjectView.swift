import SwiftUI

/// A project: name, image, houses, who is responsible, sharing and, alone in the last section, deleting
/// (CONVENTIONS.md). Controls follow the caller's level (DATABASE_API.md): the responsible person renames, adds
/// houses, shares and deletes; only an admin hands a project over. Changes need a connection (projects have no
/// revisions); offline the project is read-only.
struct ProjectView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let projectID: UUID
    @State private var nameDraft = ""
    @State private var adding = false
    /// Set once the delete succeeded, so the name field's save on disappear does not touch the deleted project.
    @State private var deleted = false

    var body: some View {
        if let project = store.projects.first(where: { $0.id == projectID }) {
            content(project)
        } else {
            ContentUnavailableView(
                "Project Not Available", systemImage: "building.2",
                description: Text("It was deleted, or it is no longer shared with you."))
        }
    }

    private func content(_ project: Project) -> some View {
        let level = store.level(on: .project(project))
        let houses = store.houses.filter { $0.project_id == project.id }
        let online = store.isOnline
        return List {
            if level.canManage {
                NameSection(
                    placeholder: "Project Name", stored: project.name, identifier: "project.name", draft: $nameDraft,
                    editable: online, footer: online ? nil : "Renaming needs a connection.",
                    save: { rename(project, to: $0) })
            }
            ImageSection(scope: .project(project), canEdit: level.canManage, needsConnection: true)
            DescriptionSection(
                stored: project.description, placeholder: "What is this project about?",
                editable: level.canManage && online,
                footer: level.canManage && !online
                    ? "Changing the description needs a connection." : nil,
                identifier: "project.description"
            ) { text in
                guard !deleted else { return }
                store.run { try await store.describeProject(project, as: text) }
            }
            Section {
                if houses.isEmpty {
                    Text(level.canManage ? "No houses yet." : "No houses are shared with you yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(houses) { house in
                    NavigationLink(value: Route.house(house.id)) {
                        RecordRow(title: house.name, subtitle: roomCount(house), systemImage: "house", state: .synced)
                    }
                }
                if level.canManage {
                    Button("Add House", systemImage: "plus") { adding = true }
                        .disabled(!online)
                        .accessibilityIdentifier("houses.new")
                }
            } header: {
                Text("Houses")
            } footer: {
                if level.canManage && !online { Text("Adding houses needs a connection.") }
            }
            CommentsSection(scope: .project(project))
            ResponsibleSection(
                scope: .project(project), current: project.responsible_id, canChange: store.isAdmin,
                canShare: level.canManage, level: level, kind: "project")
            if level.canManage {
                DeleteSection(
                    title: "Delete Project", name: project.name,
                    message: "This deletes the project with its houses, rooms, scans and drawings for everyone.",
                    footer: online ? "Removes the project for everyone with access." : "Deleting needs a connection.",
                    identifier: "project.delete", enabled: online
                ) {
                    store.run {
                        try await store.deleteProject(project)
                        deleted = true
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(level.canManage ? nameDraft.titleOrFallback("Untitled Project") : project.name)
        .refreshable { await store.refresh() }
        .syncStatusBar()
        .onAppear { nameDraft = project.name }
        .onChange(of: project.name) { _, saved in nameDraft = saved }
        .namePrompt("New House", placeholder: "House Name", isPresented: $adding) { name in
            store.run { try await store.createHouse(in: project, name: name) }
        }
    }

    private func rename(_ project: Project, to name: String) {
        guard !deleted else { return }
        store.run {
            // Checked again when the queued rename runs: a delete may have finished in between.
            guard !deleted else { return }
            do {
                try await store.renameProject(project, name: name)
            } catch {
                nameDraft = project.name
                throw error
            }
        }
    }

    private func roomCount(_ house: House) -> String {
        let count = store.rooms.filter { $0.house_id == house.id }.count
        return count == 1 ? "1 room" : "\(count) rooms"
    }
}
