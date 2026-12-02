import SwiftUI

/// A house: its name as the renamable title with Share beside it, then the image, rooms, people, sync problems and,
/// alone in the last section, deleting (CONVENTIONS.md). Members add rooms, also offline; renaming, the image, sharing and deleting need the house's
/// responsible person and a connection; handing it over needs the project's responsible person.
struct HouseView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let houseID: UUID
    @State private var adding = false
    @State private var deleted = false

    var body: some View {
        if let house = store.houses.first(where: { $0.id == houseID }),
            let project = store.projects.first(where: { $0.id == house.project_id })
        {
            content(project, house)
        } else {
            ContentUnavailableView(
                "House Not Available", systemImage: "house",
                description: Text("It was deleted, or it is no longer shared with you."))
        }
    }

    private func content(_ project: Project, _ house: House) -> some View {
        let level = store.level(on: .house(project, house))
        let rooms = store.rooms.filter { $0.house_id == house.id }
        let online = store.isOnline
        return List {
            ImageHeader(scope: .house(project, house), canEdit: level.canManage, needsConnection: true)
            DescriptionSection(
                stored: house.description, placeholder: "What is this house about?",
                editable: level.canManage && online,
                footer: level.canManage && !online
                    ? "Changing the description needs a connection." : nil,
                identifier: "house.description"
            ) { text in
                guard !deleted else { return }
                store.run { try await store.describeHouse(house, as: text) }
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
                            state: store.syncState(of: RecordKey(.room, room.id)))
                    }
                    .contextMenu { RetryMenuButton(key: RecordKey(.room, room.id)) }
                    .retrySwipe(RecordKey(.room, room.id), store: store)
                }
                if level.canContribute {
                    Button("Add Room", systemImage: "plus") { adding = true }.accessibilityIdentifier("rooms.new")
                }
            } header: {
                Text("Rooms")
            } footer: {
                if level.canContribute { Text("Rooms can also be added offline; they upload later.") }
            }
            CommentsSection(scope: .house(project, house))
            PeopleSection(
                scope: .house(project, house), current: house.responsible_id,
                canChange: store.level(on: .project(project)).canManage, canShare: level.canManage, level: level,
                kind: "house")
            SyncStatusSection(rooms: Set(rooms.map(\.id)))
            if level.canManage {
                DeleteSection(
                    title: "Delete House", name: house.name,
                    message: "This deletes the house with its rooms, scans and drawings for everyone.",
                    footer: online ? "Removes the house for everyone with access." : "Deleting needs a connection.",
                    identifier: "house.delete", enabled: online
                ) {
                    store.run {
                        try await store.deleteHouse(house)
                        deleted = true
                        dismiss()
                    }
                }
            }
        }
        .renamableTitle(house.name, canRename: level.canManage && online) { rename(house, to: $0, revert: $1) }
        .titleSummary(counted(rooms.count, "room"))
        .shareButton(.house(project, house), canShare: level.canManage, kind: "house")
        .refreshable { await store.refresh() }
        .namePrompt("New Room", placeholder: "Room Name", isPresented: $adding) { name in
            store.run { try await store.createRoom(in: house, name: name) }
        }
    }

    private func rename(_ house: House, to name: String, revert: @escaping @MainActor () -> Void) {
        guard !deleted else { return }
        store.run {
            guard !deleted else { return }
            do {
                try await store.renameHouse(house, name: name)
            } catch {
                revert()
                throw error
            }
        }
    }

    private func subtitle(_ room: Room) -> String {
        let scan =
            room.map_path == nil
            ? "Not scanned" : counted(store.annotations.filter { $0.room_id == room.id }.count, "drawing")
        return "\(room.status.label) · \(scan)"
    }
}
