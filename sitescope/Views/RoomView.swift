import ARKit
import SwiftUI

/// A room: sync problems first (only when there are any), then the image, description, the scan and drawings (files
/// in the storage-bucket), dimensions and status (database columns), comments, people and, alone in the last
/// section, deleting (CONVENTIONS.md). Its name is the inline title; Edit (Contacts style) renames it and changes the
/// image. Members (level ≥ 2) change everything inside the room, also offline, except renaming, which needs a
/// connection; removing the image, deleting and adding people need level 3; handing the room over needs level 3 on
/// its house.
struct RoomView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let roomID: UUID
    @State private var arMode: ARMode?
    /// The 3D view opens full screen: turning the model starts at the screen edge, where a pushed screen would
    /// go back instead.
    @State private var showing3D = false
    @State private var height = ""
    @State private var length = ""
    @State private var width = ""
    @State private var status = RoomStatus.planned
    @State private var deleted = false
    @State private var nameDraft = ""
    @State private var editMode = EditMode.inactive
    /// The decimal keypad has no Return key: Done above it ends editing, and ending editing saves.
    @FocusState private var editingDimension: Bool

    var body: some View {
        if let room = store.rooms.first(where: { $0.id == roomID }),
            let house = store.houses.first(where: { $0.id == room.house_id }),
            let project = store.projects.first(where: { $0.id == room.project_id })
        {
            content(project, house, room)
        } else {
            ContentUnavailableView(
                "Room Not Available", systemImage: "door.left.hand.open",
                description: Text("It was deleted, or it is no longer shared with you."))
        }
    }

    private func content(_ project: Project, _ house: House, _ room: Room) -> some View {
        let scope = AccessScope.room(project, house, room)
        let level = store.level(on: scope)
        let online = store.isOnline
        let uploaded = store.syncState(of: RecordKey(.room, room.id)) == .synced
        return List {
            SyncStatusSection(rooms: [room.id])
            NameEditSection(placeholder: "Room Name", draft: $nameDraft, editable: online, identifier: "room.name")
            ImageHeader(
                scope: scope, canEdit: level.canContribute, needsConnection: false, canRemove: level.canManage)
            DescriptionSection(
                stored: room.description, placeholder: "What should happen in this room?",
                editable: level.canContribute, identifier: "room.description"
            ) { text in
                guard !deleted else { return }
                store.run { try await store.describeRoom(room, as: text) }
            }
            // The scan is the room's main feature, so it comes before the dimensions.
            scan(room, editable: level.canContribute)
            details(room, editable: level.canContribute)
            CommentsSection(scope: scope)
            PeopleSection(
                scope: scope, current: room.responsible_id,
                canChange: store.level(on: .house(project, house)).canManage, canShare: level.canManage, level: level,
                kind: "room")
            if level.canManage {
                DeleteSection(
                    title: "Delete Room", name: room.name,
                    message: "This deletes the room with its scan and drawings for everyone.",
                    footer: online || !uploaded
                        ? "Removes the room for everyone with access." : "Deleting needs a connection.",
                    identifier: "room.delete", enabled: online || !uploaded
                ) {
                    store.run {
                        try await store.deleteRoom(room)
                        deleted = true
                        dismiss()
                    }
                }
            }
        }
        .recordEditing(
            room.name, canEdit: level.canContribute, editEnabled: true, canRename: online, draft: $nameDraft,
            editMode: $editMode
        ) { rename(room, to: $0) }
        .titleSummary(summary(room))
        .loadsImage(scope, store: store)
        .shareButton(scope, canShare: level.canManage, kind: "room")
        .refreshable { await store.refresh() }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if editingDimension {
                    Spacer()
                    Button("Done") { editingDimension = false }
                }
            }
        }
        .onAppear { show(room) }
        .onChange(of: room) { _, saved in
            if !editingDimension { show(saved) }
        }
        .onChange(of: editingDimension) { _, editing in if !editing { saveDetails(of: room) } }
        .onChange(of: status) { _, _ in saveDetails(of: room) }
        .onDisappear { saveDetails(of: room) }
        .fullScreenCover(isPresented: $showing3D) {
            NavigationStack {
                RoomModelView(room: room)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Done") { showing3D = false }.fontWeight(.semibold)
                                .accessibilityIdentifier("model.done")
                        }
                    }
            }
            .environmentObject(store)
        }
        .fullScreenCover(item: $arMode) { mode in
            ARScreen(room: room, mode: mode, manager: level.canContribute).environmentObject(store)
        }
    }

    // MARK: Sections

    @ViewBuilder private func details(_ room: Room, editable: Bool) -> some View {
        Section {
            if editable {
                DimensionField(title: "Length", text: $length, focus: $editingDimension)
                DimensionField(title: "Width", text: $width, focus: $editingDimension)
                DimensionField(title: "Height", text: $height, focus: $editingDimension)
                Picker("Status", selection: $status) {
                    ForEach(RoomStatus.allCases) { Text($0.label.localized).tag($0) }
                }.accessibilityIdentifier("room.status")
            } else {
                LabeledContent("Length", value: Self.metres(room.length))
                LabeledContent("Width", value: Self.metres(room.width))
                LabeledContent("Height", value: Self.metres(room.height))
                LabeledContent("Status", value: room.status.label.localized)
            }
            LabeledContent("Area", value: area(room).map { "\(Self.number($0)) m²" } ?? "–")
        } header: {
            Text("Details")
        } footer: {
            if editable {
                if parsed == nil {
                    Text(
                        "Use positive numbers in metres, e.g. \(Self.number(4.25)). Nothing is saved until all are valid."
                    )
                    .foregroundStyle(Color("Warning"))
                } else {
                    Text("Metres, saved when you tap Done. Leave empty if unknown.")
                }
            }
        }
    }

    @ViewBuilder private func scan(_ room: Room, editable: Bool) -> some View {
        Section {
            if !Self.canScan {
                Label("Scanning needs an iPhone with AR", systemImage: "camera.viewfinder")
                    .foregroundStyle(.secondary)
            } else if room.map_path == nil {
                if editable {
                    Button("Scan Room", systemImage: "camera.viewfinder") { arMode = .mapping }
                        .accessibilityIdentifier("room.scan")
                } else {
                    Label("Not scanned yet", systemImage: "viewfinder").foregroundStyle(.secondary)
                }
            } else {
                Button("View in AR", systemImage: "arkit") { arMode = .walkthrough }
                    .accessibilityIdentifier("room.view")
                if editable {
                    Button("Draw in AR", systemImage: "pencil.tip.crop.circle") { arMode = .editing }
                        .accessibilityIdentifier("room.draw")
                }
            }
            // The 3D model needs no camera, so it also opens on phones without AR and offline.
            if !(room.surfaces ?? []).isEmpty || store.annotations.contains(where: { $0.room_id == room.id }) {
                Button("View in 3D", systemImage: "cube") { showing3D = true }
                    .accessibilityIdentifier("room.view3D")
            }
            let drawings = store.annotations.filter { $0.room_id == room.id }
            if !drawings.isEmpty {
                NavigationLink {
                    DrawingListView(roomID: room.id, editable: editable)
                } label: {
                    LabeledContent {
                        Text("\(drawings.count)")
                    } label: {
                        Label("Drawings", systemImage: "scribble")
                    }
                }
                .accessibilityIdentifier("room.drawings")
            }
            NavigationLink {
                TrackingTipsView()
            } label: {
                Label("Scanning Tips", systemImage: "lightbulb")
            }
        } header: {
            Text("Scan")
        } footer: {
            Text(
                !Self.canScan
                    ? "Scanning and AR need an iPhone with a camera that supports AR."
                    : room.map_path == nil
                        ? "Scan the room once; drawings are placed on its walls and surfaces. Works offline."
                        : "Drawings appear in place once the iPhone recognizes the room.")
        }
    }

    private func summary(_ room: Room) -> String {
        room.map_path == nil
            ? "Not scanned" : counted(store.annotations.filter { $0.room_id == room.id }.count, "drawing")
    }

    /// Whether this device can scan and show rooms in AR (not the simulator, not iPhones without world tracking).
    private static var canScan: Bool { ARWorldTrackingConfiguration.isSupported }

    // MARK: Editing

    private func show(_ room: Room) {
        height = room.height.map(Self.number) ?? ""
        length = room.length.map(Self.number) ?? ""
        width = room.width.map(Self.number) ?? ""
        status = room.status
    }

    private func rename(_ room: Room, to name: String) {
        guard !deleted else { return }
        store.run {
            guard !deleted else { return }
            do {
                try await store.renameRoom(room, name: name)
            } catch {
                nameDraft = room.name
                throw error
            }
        }
    }

    /// The typed dimensions; nil while one is not a positive number.
    private var parsed: (height: Double?, length: Double?, width: Double?)? {
        guard let h = Self.parse(height), let l = Self.parse(length), let w = Self.parse(width) else { return nil }
        return (h, l, w)
    }
    private func saveDetails(of room: Room) {
        guard !deleted, let parsed else { return }
        guard
            parsed.height != room.height || parsed.length != room.length || parsed.width != room.width
                || status != room.status
        else { return }
        var updated = room
        updated.height = parsed.height
        updated.length = parsed.length
        updated.width = parsed.width
        updated.status = status
        store.run { try await store.updateRoomDetails(updated) }
    }
    /// While editing, the area of what is typed; the database computes the stored one.
    private func area(_ room: Room) -> Double? {
        guard let parsed else { return room.area }
        guard let length = parsed.length, let width = parsed.width else { return nil }
        return length * width
    }

    /// Empty text is "unknown" (`.some(nil)`); text that is not a positive number is invalid (`nil`).
    private static func parse(_ text: String) -> Double?? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        if trimmed.isEmpty { return .some(nil) }
        guard let value = Double(trimmed), value > 0 else { return nil }
        return .some(value)
    }
    private static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }
    private static func metres(_ value: Double?) -> String { value.map { "\(number($0)) m" } ?? "–" }
}

/// A dimension in metres with a decimal keypad.
private struct DimensionField: View {
    let title: String
    @Binding var text: String
    var focus: FocusState<Bool>.Binding
    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField("–", text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    .focused(focus)
                    .accessibilityLabel("\(title) in metres")
                Text("m").foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
    }
}
