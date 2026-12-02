import PhotosUI
import SwiftUI

/// Where a list row leads. Values, not views, so navigation state stays small and restorable.
enum Route: Hashable {
    case project(UUID)
    case house(UUID)
    case room(UUID)
}

/// The prompt for creating a project, house or room: an alert with one text field. Names are then changed through
/// the title menu (`renamableTitle`).
struct NamePrompt: ViewModifier {
    let title: String
    let placeholder: String
    @Binding var isPresented: Bool
    let save: (String) -> Void
    @State private var text = ""

    func body(content: Content) -> some View {
        content.alert(title, isPresented: $isPresented) {
            TextField(placeholder, text: $text).textInputAutocapitalization(.words)
            Button("Create") { save(text) }.disabled(DisplayName.normalized(text) == nil)
            Button("Cancel", role: .cancel) {}
        }
        .onChange(of: isPresented) { _, shown in
            if shown { text = "" }
        }
    }
}

extension View {
    func namePrompt(
        _ title: String, placeholder: String, isPresented: Binding<Bool>, save: @escaping (String) -> Void
    ) -> some View {
        modifier(NamePrompt(title: title, placeholder: placeholder, isPresented: isPresented, save: save))
    }
}

/// The destructive action of a screen, alone in its last section with a footer (CONVENTIONS.md). The confirmation
/// is attached to its button, names the item and offers Cancel.
struct DeleteSection: View {
    let title: String
    let name: String
    let message: String
    let footer: String
    let identifier: String
    var enabled = true
    let delete: () -> Void
    @State private var confirming = false

    var body: some View {
        // HIG (Buttons, Action sheets): keep the destructive action apart from safe ones and confirm it, because
        // it can't be undone.
        Section {
            Button(title, role: .destructive) { confirming = true }
                .disabled(!enabled)
                .accessibilityIdentifier(identifier)
                .confirmationDialog("Delete “\(name)”?", isPresented: $confirming, titleVisibility: .visible) {
                    Button(title, role: .destructive, action: delete).accessibilityIdentifier("\(identifier).confirm")
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(message + " This can’t be undone.")
                }
        } footer: {
            Text(footer)
        }
    }
}

/// The image of a project, house or room as the first thing on its screen. Tapping it, or the placeholder tile when
/// there is none yet, opens Photos. The image is scaled to at most 1600 px and stored as JPEG in the storage-bucket.
struct ImageHeader: View {
    @EnvironmentObject var store: Store
    let scope: AccessScope
    let canEdit: Bool
    /// Project and house images need a connection; room images are saved on the phone and upload later.
    let needsConnection: Bool
    @State private var image: UIImage?
    @State private var selection: PhotosPickerItem?
    @State private var saving = false

    private var available: Bool { canEdit && (!needsConnection || store.isOnline) }

    var body: some View {
        Group {
            if image != nil || canEdit {
                Section {
                    if canEdit {
                        // Built here: the picker's label closure is Sendable and can't read the view's state.
                        let tile = ImageTile(image: image, saving: saving, available: available)
                        PhotosPicker(selection: $selection, matching: .images) { tile }
                            .buttonStyle(.plain)
                            .disabled(!available || store.busy || saving)
                            .accessibilityLabel(image == nil ? "Add Image" : "Change Image")
                            .accessibilityIdentifier("image.choose")
                    } else {
                        ImageTile(image: image, saving: saving, available: available)
                            .accessibilityLabel("Image of \(scope.name)")
                    }
                } footer: {
                    if canEdit && !available && needsConnection { Text("Changing the image needs a connection.") }
                }
                .listRowInsets(EdgeInsets())
            }
        }
        .task(id: store.imageVersion) { await load() }
        .onChange(of: selection) { _, item in
            guard let item else { return }
            saving = true
            store.run {
                defer {
                    selection = nil
                    saving = false
                }
                guard let data = try await item.loadTransferable(type: Data.self),
                    let jpeg = Self.jpeg(from: data)
                else { throw AppError.message("This photo can’t be used.") }
                try await store.setImage(jpeg, of: scope)
            }
        }
    }

    private func load() async {
        image = await store.imageData(of: scope).flatMap(UIImage.init)
    }
    /// At most 1600 px on the long side, so images stay small on the phone and in the storage-bucket.
    private static func jpeg(from data: Data) -> Data? {
        guard let source = UIImage(data: data) else { return nil }
        let scale = min(1, 1600 / max(source.size.width, source.size.height, 1))
        let size = CGSize(width: source.size.width * scale, height: source.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            source.draw(in: CGRect(origin: .zero, size: size))
        }.jpegData(compressionQuality: 0.8)
    }
}

/// The description of a project, house or room (a database column), edited in place like Notes: saved when editing
/// ends or the screen goes away, and only if it changed. Read-only without the right or, where `needsConnection`,
/// offline.
struct DescriptionSection: View {
    let stored: String?
    let placeholder: String
    let editable: Bool
    var footer: String?
    let identifier: String
    let save: (String) -> Void
    @State private var draft = ""
    @FocusState private var editing: Bool

    // The modifiers sit on the field, not on the Section: a List applies a section's modifiers to each of its
    // parts (header, rows), which showed two Done buttons and saved twice.
    var body: some View {
        Section {
            if editable {
                TextField(placeholder, text: $draft, axis: .vertical)
                    .lineLimit(3...12)
                    .focused($editing)
                    .accessibilityIdentifier(identifier)
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            if editing {
                                Spacer()
                                Button("Done") { editing = false }
                            }
                        }
                    }
                    .onAppear { draft = stored ?? "" }
                    .onChange(of: stored) { _, saved in if !editing { draft = saved ?? "" } }
                    .onChange(of: editing) { _, now in if !now { commit() } }
                    .onDisappear { commit() }
            } else {
                Text(stored ?? "No description").foregroundStyle(stored == nil ? .secondary : .primary)
            }
        } header: {
            Text("Description")
        } footer: {
            if let footer { Text(footer) }
        }
    }

    private func commit() {
        guard draft.trimmingCharacters(in: .whitespacesAndNewlines) != (stored ?? "") else { return }
        save(draft)
    }
}

/// The image, or a placeholder that says what tapping does. A spinner covers it while a new one is saved.
private struct ImageTile: View {
    let image: UIImage?
    let saving: Bool
    let available: Bool

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(maxWidth: .infinity, minHeight: 180, maxHeight: 220).clipped()
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "photo.badge.plus").font(.largeTitle)
                    Text("Add Image").font(.headline)
                }
                .foregroundStyle(available ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(maxWidth: .infinity, minHeight: 140)
            }
            if saving {
                ProgressView().controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.ultraThinMaterial)
            }
        }
        .contentShape(.rect)
    }
}

/// A list row: icon, title and a secondary line, with the record's sync state at the trailing edge.
struct RecordRow: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let state: ItemSyncState
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility sizes the badge goes under the text, so long names keep the full row width.
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
        layout {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: systemImage).foregroundStyle(.tint).accessibilityHidden(true)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            SyncBadge(state: state)
        }
        .accessibilityElement(children: .combine)
    }
}
