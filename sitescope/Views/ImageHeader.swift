import PhotosUI
import SwiftUI

/// The image of a project, house or room as the first thing on its screen. Outside edit mode it is only shown (and
/// the section is left out when there is none). In edit mode it gets an Edit menu, as in Contacts: Choose Photo,
/// Take Photo (when there is a camera) and Remove. Images are scaled to at most 1600 px and stored as JPEG in the
/// storage-bucket. The screen loads the image (`loadsImage`); this row only shows it.
struct ImageHeader: View {
    @Environment(AppViewModel.self) var appModel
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
    private var available: Bool { !needsConnection || appModel.isOnline }
    private static var hasCamera: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        let data = appModel.image(of: scope)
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
                appModel.run {
                    defer { saving = false }
                    try await appModel.removeImage(of: scope)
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
                    .disabled(!appModel.isOnline)
                    .accessibilityIdentifier("image.remove")
            }
        } label: {
            Text("Edit").font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 6)
                .background(.thinMaterial, in: .capsule)
        }
        .padding(12)
        .disabled(!available || appModel.busy || saving)
        .accessibilityLabel(image == nil ? "Add Image" : "Edit Image")
        .accessibilityIdentifier("image.edit")
    }

    private func save(_ data: Data?) {
        saving = true
        appModel.run {
            defer { saving = false }
            guard let data, let jpeg = Self.jpeg(from: data) else {
                throw AppError.message("This photo can’t be used.")
            }
            try await appModel.setImage(jpeg, of: scope)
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
    func loadsImage(_ scope: AccessScope, appModel: AppViewModel) -> some View {
        task(id: appModel.imageVersion) { await appModel.loadImage(of: scope) }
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
