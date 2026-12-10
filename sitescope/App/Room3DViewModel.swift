import Foundation
import RealityKit

/// Files handed to the share sheet.
struct SharedFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// The state of the 3D view (T-009): the pinned photos as textures, the RealityKit scene and the export. The file
/// contents are built in `RoomExport`; this writes them to a temporary folder for the share sheet.
@MainActor @Observable final class Room3DViewModel {
    enum ExportFormat { case usdz, obj }

    /// Photo textures by path; nil while they load.
    private(set) var textures: [String: TextureResource]?
    private(set) var exporting = false
    /// The exported files; the share sheet clears it when it closes.
    var shared: SharedFiles?
    /// The scene of the 3D view, made once by the view's container. Not published: it changes no state on screen.
    @ObservationIgnored private(set) var scene: Room3DScene?
    /// Shows the surfaces exactly as scanned instead of the cleaned-up room (`RoomShell`).
    var asScanned = false
    /// Where photos come from; nil in previews, which show the model without photos.
    @ObservationIgnored private let repository: DataRepository?

    init(repository: DataRepository? = nil) { self.repository = repository }

    /// The room's model, as the screen shows and exports it.
    func model(of room: Room, drawings: [Drawing]) -> RoomGeometry {
        let surfaces = room.surfaces ?? []
        return RoomGeometry(surfaces: asScanned ? surfaces : RoomShell.clean(surfaces), drawings: drawings)
    }

    /// The scene for the container: made on first use, updated afterwards.
    func scene(for model: RoomGeometry, textures: [String: TextureResource]) -> Room3DScene {
        if let scene {
            scene.update(model, textures: textures)
            return scene
        }
        let made = Room3DScene(model: model, textures: textures)
        scene = made
        return made
    }
    func resetView() { scene?.reset() }

    /// Loads every pinned photo before the model is shown; one that can't be loaded is left out. Photos already
    /// loaded stay, so a new drawing doesn't reload them. Without a repository (previews) there are no photos.
    func loadTextures(for model: RoomGeometry) async {
        var loaded = textures ?? [:]
        if let repository {
            for path in Set(model.images.map(\.path)) where loaded[path] == nil {
                // A photo that can't be downloaded or decoded is left out of the model, as described above.
                guard let data = try? await repository.downloadAsset(path: path),
                    let texture = try? await SpatialImageAsset.loadTexture(data)
                else { continue }
                loaded[path] = texture
            }
        }
        guard !Task.isCancelled else { return }
        textures = loaded
    }

    /// Writes the files to a temporary folder and opens the share sheet. USDZ includes the pinned photos as
    /// textures (from the phone's copy, downloaded if needed); a photo that can't be loaded is left out.
    func export(_ model: RoomGeometry, named name: String, as format: ExportFormat) async throws {
        exporting = true
        defer { exporting = false }
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let base = Self.fileName(name)
        switch format {
        case .usdz:
            var images: [Data?] = []
            for image in model.images {
                // A photo that can't be loaded is left out of the export, as described above.
                images.append(try? await repository?.downloadAsset(path: image.path))
            }
            let url = folder.appendingPathComponent("\(base).usdz")
            try RoomExport.usdz(model, images: images).write(to: url)
            shared = SharedFiles(urls: [url])
        case .obj:
            let (obj, mtl) = RoomExport.obj(model, materialFile: "\(base).mtl")
            let objURL = folder.appendingPathComponent("\(base).obj")
            let mtlURL = folder.appendingPathComponent("\(base).mtl")
            try Data(obj.utf8).write(to: objURL)
            try Data(mtl.utf8).write(to: mtlURL)
            shared = SharedFiles(urls: [objURL, mtlURL])
        }
    }

    /// The room name without characters that are not allowed in file names.
    static func fileName(_ name: String) -> String {
        let cleaned = name.components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|")).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Room" : cleaned
    }
}
