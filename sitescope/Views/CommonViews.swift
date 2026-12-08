import PhotosUI
import SwiftUI

/// Where a list row leads. Values, not views, so navigation state stays small and restorable.
enum Route: Hashable {
    case project(UUID)
    case house(UUID)
    case room(UUID)
    case settings
    case language
}

/// The prompt for creating a project, house or room: an alert with one text field. Names are then changed in edit
/// mode (`recordEditing`).
struct NamePrompt: ViewModifier {
    let title: String
    let placeholder: String
    @Binding var isPresented: Bool
    let save: (String) -> Void
    @State private var text = ""

    func body(content: Content) -> some View {
        content.alert(title.localized, isPresented: $isPresented) {
            TextField(placeholder.localized, text: $text).textInputAutocapitalization(.words)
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
    /// Only when deleting isn't possible right now (offline).
    let footer: String?
    let identifier: String
    var enabled = true
    let delete: () -> Void
    @State private var confirming = false

    var body: some View {
        // HIG (Buttons, Action sheets): keep the destructive action apart from safe ones and confirm it, because
        // it can't be undone.
        Section {
            Button(title.localized, role: .destructive) { confirming = true }
                .disabled(!enabled)
                .accessibilityIdentifier(identifier)
                .confirmationDialog("Delete “\(name)”?", isPresented: $confirming, titleVisibility: .visible) {
                    Button(title.localized, role: .destructive, action: delete).accessibilityIdentifier(
                        "\(identifier).confirm")
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(message.localized + " " + "This can’t be undone.".localized)
                }
        } footer: {
            if let footer { Text(footer.localized) }
        }
    }
}

/// The image of a project, house or room as the first thing on its screen. Outside edit mode it is only shown (and
/// the section is left out when there is none). In edit mode it gets an Edit menu, as in Contacts: Choose Photo,
/// Take Photo (when there is a camera) and Remove. Images are scaled to at most 1600 px and stored as JPEG in the
/// storage-bucket. The screen loads the image (`loadsImage`); this row only shows it.
struct ImageHeader: View {
    @EnvironmentObject var store: Store
    @Environment(\.editMode) private var editMode
    let scope: AccessScope
    let canEdit: Bool
    /// Project and house images need a connection; room images are saved on the phone and upload later.
    let needsConnection: Bool
    /// Removing deletes the file in the storage-bucket, which needs a connection and the responsible person.
    let canRemove: Bool
    @State private var image: UIImage?
    @State private var selection: PhotosPickerItem?
    @State private var saving = false
    @State private var choosing = false
    @State private var takingPhoto = false
    @State private var confirmingRemove = false

    private var editing: Bool { editMode?.wrappedValue == .active && canEdit }
    private var available: Bool { !needsConnection || store.isOnline }
    private static var hasCamera: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        let data = store.image(of: scope)
        Group {
            if data != nil || editing {
                Section {
                    ImageTile(image: image, saving: saving)
                        .overlay(alignment: .bottomTrailing) { if editing { editMenu } }
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(image == nil ? "No image" : "Image of \(scope.name)")
                } footer: {
                    if editing && !available { Text("Changing the image needs a connection.") }
                }
                .listRowInsets(EdgeInsets())
            }
        }
        .task(id: data) { image = data.flatMap(UIImage.init) }
        .photosPicker(isPresented: $choosing, selection: $selection, matching: .images)
        .fullScreenCover(isPresented: $takingPhoto) {
            CameraPicker { photo in save(photo.jpegData(compressionQuality: 1)) }.ignoresSafeArea()
        }
        .confirmationDialog("Remove the image?", isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button("Remove Image", role: .destructive) {
                saving = true
                store.run {
                    defer { saving = false }
                    try await store.removeImage(of: scope)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It is removed for everyone with access.")
        }
        .onChange(of: selection) { _, item in
            guard let item else { return }
            selection = nil
            Task { save(try? await item.loadTransferable(type: Data.self)) }
        }
    }

    private var editMenu: some View {
        Menu {
            Button("Choose Photo", systemImage: "photo.on.rectangle") { choosing = true }
                .accessibilityIdentifier("image.choose")
            if Self.hasCamera {
                Button("Take Photo", systemImage: "camera") { takingPhoto = true }
                    .accessibilityIdentifier("image.camera")
            }
            if image != nil && canRemove {
                Button("Remove", systemImage: "trash", role: .destructive) { confirmingRemove = true }
                    .disabled(!store.isOnline)
                    .accessibilityIdentifier("image.remove")
            }
        } label: {
            Text("Edit").font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 6)
                .background(.thinMaterial, in: .capsule)
        }
        .padding(12)
        .disabled(!available || store.busy || saving)
        .accessibilityLabel(image == nil ? "Add Image" : "Edit Image")
        .accessibilityIdentifier("image.edit")
    }

    private func save(_ data: Data?) {
        saving = true
        store.run {
            defer { saving = false }
            guard let data, let jpeg = Self.jpeg(from: data) else {
                throw AppError.message("This photo can’t be used.")
            }
            try await store.setImage(jpeg, of: scope)
        }
    }
    /// At most 1600 px on the long side, so images stay small on the phone and in the storage-bucket.
    static func jpeg(from data: Data) -> Data? {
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

extension View {
    /// Loads the image of `scope` for its screen, again whenever images change (a new one, a refresh, another
    /// account). Put it on the screen's List, which always exists, unlike the image row.
    func loadsImage(_ scope: AccessScope, store: Store) -> some View {
        task(id: store.imageVersion) { await store.loadImage(of: scope) }
    }
}

/// The system camera for Take Photo; hands back the photo and closes.
struct CameraPicker: UIViewControllerRepresentable {
    let taken: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }
        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let photo = info[.originalImage] as? UIImage { parent.taken(photo) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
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
                TextField(placeholder.localized, text: $draft, axis: .vertical)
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
            if let footer { Text(footer.localized) }
        }
    }

    private func commit() {
        guard draft.trimmingCharacters(in: .whitespacesAndNewlines) != (stored ?? "") else { return }
        save(draft)
    }
}

/// The image, or in edit mode a placeholder for adding one. A spinner covers it while a new one is saved.
private struct ImageTile: View {
    let image: UIImage?
    let saving: Bool

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(maxWidth: .infinity, minHeight: 180, maxHeight: 220).clipped()
            } else {
                Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 140)
            }
            if saving {
                ProgressView().controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.ultraThinMaterial)
            }
        }
    }
}

/// A list row: icon, title and a secondary line, with the record's sync state at the trailing edge.
struct RecordRow: View {
    @EnvironmentObject var store: Store
    let title: String
    let subtitle: String
    let systemImage: String
    let state: ItemSyncState
    /// The place whose image replaces the symbol once it is loaded; nil keeps the symbol.
    var scope: AccessScope?
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var thumbnailSize: CGFloat = 40

    var body: some View {
        // At accessibility sizes the badge goes under the text, so long names keep the full row width.
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
        layout {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(subtitle.localized).font(.subheadline).foregroundStyle(.secondary)
                }
            } icon: {
                if let data = scope.flatMap(store.image(of:)), let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: thumbnailSize, height: thumbnailSize)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: systemImage).foregroundStyle(.tint).accessibilityHidden(true)
                }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            SyncBadge(state: state)
        }
        .accessibilityElement(children: .combine)
        .task(id: store.imageVersion) { if let scope { await store.loadImage(of: scope) } }
    }
}
