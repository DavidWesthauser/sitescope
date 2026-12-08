import SwiftUI

/// A project: sync problems first (only when there are any), then the image, description, houses, comments, people
/// and, alone in the last section, deleting (CONVENTIONS.md). Its name is the inline title; Edit (Contacts style)
/// renames it and changes the image. Controls follow the caller's level (DATABASE_API.md): the responsible person
/// edits, adds houses, adds people and deletes; only an admin hands a project over. Changes need a connection
/// (projects have no changes_count); offline the project is read-only.
struct ProjectView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let projectID: UUID
    @State private var adding = false
    @State private var nameDraft = ""
    @State private var editMode = EditMode.inactive
    /// Set once the delete succeeded, so the title's save on disappear does not touch the deleted project.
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
            SyncStatusSection(rooms: Set(store.rooms.filter { $0.project_id == project.id }.map(\.id)))
            NameEditSection(
                placeholder: "Project Name", draft: $nameDraft, editable: online, identifier: "project.name")
            ImageHeader(
                scope: .project(project), canEdit: level.canManage, needsConnection: true, canRemove: level.canManage)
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
                        RecordRow(
                            title: house.name, subtitle: roomCount(house), systemImage: "house", state: .synced,
                            scope: .house(project, house))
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
            PeopleSection(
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
        .recordEditing(
            project.name, canEdit: level.canManage, editEnabled: online, canRename: online, draft: $nameDraft,
            editMode: $editMode
        ) { rename(project, to: $0) }
        .titleSummary(summary(project, houses))
        .loadsImage(.project(project), store: store)
        .shareButton(.project(project), canShare: level.canManage, kind: "project")
        .refreshable { await store.refresh() }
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
        counted(store.rooms.filter { $0.house_id == house.id }.count, "room")
    }
    private func summary(_ project: Project, _ houses: [House]) -> String {
        let rooms = store.rooms.filter { $0.project_id == project.id }.count
        return counted(houses.count, "house") + " · " + counted(rooms, "room")
    }
}
