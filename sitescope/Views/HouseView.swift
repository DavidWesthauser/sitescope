import SwiftUI

/// A house: sync problems first (only when there are any), then the image, description, rooms, comments, people and,
/// alone in the last section, deleting (CONVENTIONS.md). Its name is the inline title; Edit (Contacts style) renames
/// it and changes the image. Members add rooms, also offline; editing, adding people and deleting need the house's
/// responsible person and a connection; handing it over needs the project's responsible person.
struct HouseView: View {
    @Environment(AppViewModel.self) var appModel
    @Environment(\.dismiss) private var dismiss
    let houseID: UUID
    @State private var adding = false
    @State private var nameDraft = ""
    @State private var editMode = EditMode.inactive
    @State private var deleted = false

    var body: some View {
        if let house = appModel.houses.first(where: { $0.id == houseID }),
            let project = appModel.projects.first(where: { $0.id == house.project_id })
        {
            content(project, house)
        } else {
            ContentUnavailableView(
                "House Not Available", systemImage: "house",
                description: Text("It was deleted, or it is no longer shared with you."))
        }
    }

    private func content(_ project: Project, _ house: House) -> some View {
        let level = appModel.level(on: .house(project, house))
        let rooms = appModel.rooms.filter { $0.house_id == house.id }
        let online = appModel.isOnline
        return List {
            SyncStatusSection(rooms: Set(rooms.map(\.id)))
            NameEditSection(
                placeholder: "House Name", draft: $nameDraft, editable: online, identifier: "house.name")
            ImageHeader(
                scope: .house(project, house), canEdit: level.canManage, needsConnection: true,
                canRemove: level.canManage)
            DescriptionSection(
                stored: house.description, placeholder: "What is this house about?",
                editable: level.canManage && online,
                footer: level.canManage && !online
                    ? "Changing the description needs a connection." : nil,
                identifier: "house.description"
            ) { text in
                guard !deleted else { return }
                appModel.run { try await appModel.describeHouse(house, as: text) }
            }
            Section {
                if rooms.isEmpty {
                    Text(level.canContribute ? "No rooms yet." : "No rooms are shared with you yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(rooms) { room in
                    NavigationLink(value: Route.room(room.id)) {
                        RecordRow(
                            title: room.name, subtitle: subtitle(room),
                            systemImage: room.map_path == nil ? "viewfinder" : "cube.transparent",
                            state: appModel.syncState(of: RecordKey(.room, room.id)), scope: .room(project, house, room)
                        )
                    }
                    .contextMenu { RetryMenuButton(key: RecordKey(.room, room.id)) }
                    .retrySwipe(RecordKey(.room, room.id), appModel: appModel)
                }
                if level.canContribute {
                    Button("Add Room", systemImage: "plus") { adding = true }.accessibilityIdentifier("rooms.new")
                }
            } header: {
                Text("Rooms")
            }
            CommentsSection(scope: .house(project, house))
            PeopleSection(
                scope: .house(project, house), current: house.responsible_id,
                canChange: appModel.level(on: .project(project)).canManage, canShare: level.canManage, level: level,
                kind: "house")
            if level.canManage {
                DeleteSection(
                    title: "Delete House", name: house.name,
                    message: "This deletes the house with its rooms, scans and drawings for everyone.",
                    footer: online ? nil : "Deleting needs a connection.",
                    identifier: "house.delete", enabled: online
                ) {
                    appModel.run {
                        try await appModel.deleteHouse(house)
                        deleted = true
                        dismiss()
                    }
                }
            }
        }
        .recordEditing(
            house.name, canEdit: level.canManage, editEnabled: online, canRename: online, draft: $nameDraft,
            editMode: $editMode
        ) { rename(house, to: $0) }
        .titleSummary(counted(rooms.count, "room"))
        .loadsImage(.house(project, house), appModel: appModel)
        .shareButton(.house(project, house), canShare: level.canManage, kind: "house")
        .refreshable { await appModel.refresh() }
        .namePrompt("New Room", placeholder: "Room Name", isPresented: $adding) { name in
            appModel.run { try await appModel.createRoom(in: house, name: name) }
        }
    }

    private func rename(_ house: House, to name: String) {
        guard !deleted else { return }
        appModel.run {
            guard !deleted else { return }
            do {
                try await appModel.renameHouse(house, name: name)
            } catch {
                nameDraft = house.name
                throw error
            }
        }
    }

    private func subtitle(_ room: Room) -> String {
        let scan =
            room.map_path == nil
            ? "Not scanned" : counted(appModel.annotations.filter { $0.room_id == room.id }.count, "drawing")
        return "\(room.status.label.localized) · \(scan)"
    }
}
