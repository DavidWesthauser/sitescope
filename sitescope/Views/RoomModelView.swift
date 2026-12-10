import RealityKit
import SwiftUI
import UIKit

/// A scanned room as a 3D model, anywhere and offline, without the camera (T-009). Shows the saved surfaces and the
/// drawings where AR places them (`RoomModel`). One finger turns, two fingers move, pinching zooms, a double tap
/// or Reset View goes back to the start. Pinned photos are loaded first, so the model appears complete at once.
/// By default walls and floor are cleaned up (`RoomShell`); the menu also shows the surfaces as scanned, and the
/// export takes what is shown.
struct RoomModelView: View {
    @EnvironmentObject var store: Store
    let room: Room
    /// Set by previews, which have no signed-in store.
    var drawings: [Annotation]?
    @State private var scene: RoomModelScene?
    @State private var shared: SharedFiles?
    @State private var exporting = false
    /// Shows the surfaces exactly as scanned instead of the cleaned-up room (`RoomShell`).
    @State private var asScanned = false
    /// Photo textures by path; nil while they load.
    @State private var textures: [String: TextureResource]?

    var body: some View {
        let surfaces = room.surfaces ?? []
        let model = RoomModel(
            surfaces: asScanned ? surfaces : RoomShell.clean(surfaces),
            drawings: drawings ?? store.annotations.filter { $0.room_id == room.id })
        Group {
            if model.isEmpty {
                ContentUnavailableView(
                    "No Scan Yet", systemImage: "cube.transparent",
                    description: Text("Scan “\(room.name)” on an iPhone to see it in 3D."))
            } else if let textures = textures ?? (model.images.isEmpty ? [:] : nil) {
                RoomModelContainer(model: model, textures: textures, scene: $scene)
                    .ignoresSafeArea(edges: .bottom)
                    .accessibilityElement()
                    .accessibilityLabel("3D model of “\(room.name)”")
                    .accessibilityHint("Drag to turn, pinch to zoom, two fingers to move.")
                    .safeAreaInset(edge: .bottom) {
                        Text("Drag to turn · Pinch to zoom · Two fingers to move")
                            .font(.footnote).foregroundStyle(.secondary)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(.regularMaterial, in: Capsule())
                            .padding(.bottom, 8)
                            .accessibilityHidden(true)
                    }
            } else {
                ProgressView("Loading photos…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemGroupedBackground))
            }
        }
        .task(id: model.images.map(\.path)) { await loadTextures(for: model) }
        .navigationTitle(room.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !model.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Reset View", systemImage: "arrow.counterclockwise") { scene?.reset() }
                        .accessibilityIdentifier("model.reset")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Model", selection: $asScanned) {
                            Label("Cleaned Up", systemImage: "cube").tag(false)
                            Label("As Scanned", systemImage: "square.3.layers.3d").tag(true)
                        }
                    } label: {
                        Label("Model", systemImage: asScanned ? "square.3.layers.3d" : "cube")
                    }
                    .accessibilityIdentifier("model.mode")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("3D Model with Photos (USDZ)", systemImage: "cube") { export(model, as: .usdz) }
                        Button("Mesh Only (OBJ)", systemImage: "square.grid.3x3") { export(model, as: .obj) }
                    } label: {
                        if exporting { ProgressView() } else { Label("Export", systemImage: "square.and.arrow.up") }
                    }
                    .disabled(exporting)
                    .accessibilityIdentifier("model.export")
                }
            }
        }
        .sheet(item: $shared) { ShareSheet(items: $0.urls) }
    }

    private enum ExportFormat { case usdz, obj }

    /// Loads every pinned photo before the model is shown; one that can't be loaded is left out. Photos already
    /// loaded stay, so a new drawing doesn't reload them.
    private func loadTextures(for model: RoomModel) async {
        var loaded = textures ?? [:]
        let repository = drawings == nil ? try? store.requireRepository() : nil
        if let repository {
            for path in Set(model.images.map(\.path)) where loaded[path] == nil {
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
    private func export(_ model: RoomModel, as format: ExportFormat) {
        exporting = true
        Task {
            defer { exporting = false }
            do {
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
                    "export-\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let base = Self.fileName(room.name)
                switch format {
                case .usdz:
                    let repository = drawings == nil ? try? store.requireRepository() : nil
                    var images: [Data?] = []
                    for image in model.images {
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
            } catch { store.error = error.localizedDescription }
        }
    }

    /// The room name without characters that are not allowed in file names.
    static func fileName(_ name: String) -> String {
        let cleaned = name.components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|")).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Room" : cleaned
    }
}

/// Files handed to the share sheet.
private struct SharedFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// The system share sheet (AirDrop, Files, Mail, Quick Look of USDZ).
private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct RoomModelContainer: UIViewRepresentable {
    let model: RoomModel
    let textures: [String: TextureResource]
    @Binding var scene: RoomModelScene?

    func makeUIView(context: Context) -> ARView {
        let built = RoomModelScene(model: model, textures: textures)
        DispatchQueue.main.async { scene = built }
        return built.view
    }
    func updateUIView(_ view: ARView, context: Context) {
        scene?.update(model, textures: textures)
    }
}

/// The RealityKit side: a camera-less `ARView`, one entity per mesh, and an orbiting camera.
@MainActor final class RoomModelScene: NSObject, UIGestureRecognizerDelegate {
    let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
    private let camera = PerspectiveCamera()
    private let content = AnchorEntity(world: .zero)
    private var model: RoomModel
    private var orbit: OrbitCamera
    private var textures: [String: TextureResource]

    init(model: RoomModel, textures: [String: TextureResource] = [:]) {
        self.model = model
        self.textures = textures
        orbit = OrbitCamera(framing: model.bounds ?? RoomModel.Bounds(lower: .zero, upper: .zero))
        super.init()
        let cameraAnchor = AnchorEntity(world: .zero)
        cameraAnchor.addChild(camera)
        view.scene.addAnchor(cameraAnchor)
        view.scene.addAnchor(content)
        view.renderOptions.insert(.disableMotionBlur)
        build()
        moveCamera()
        addGestures()
        view.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: ARView, _) in
            self?.build()
        }
    }

    func update(_ new: RoomModel, textures newTextures: [String: TextureResource]? = nil) {
        let texturesChanged = newTextures.map { Set($0.keys) != Set(textures.keys) } ?? false
        guard new != model || texturesChanged else { return }
        model = new
        if let newTextures { textures = newTextures }
        build()
    }

    func reset() {
        orbit = OrbitCamera(framing: model.bounds ?? RoomModel.Bounds(lower: .zero, upper: .zero))
        moveCamera()
    }

    // MARK: Content

    private func color(_ color: UIColor) -> UIColor { color.resolvedColor(with: view.traitCollection) }

    private func build() {
        view.environment.background = .color(color(.systemGroupedBackground))
        content.children.removeAll()
        add(model.floors, color: .systemGray3, opacity: 0.75)
        add(model.walls, color: .systemGray4, opacity: 0.55)
        add(model.ceilings, color: .systemGray5, opacity: 0.18)
        add(model.edges, color: .systemGray, opacity: 1)
        // The same colour as drawings in AR.
        add(model.drawings, color: .systemCyan, opacity: 1)
        for image in model.images {
            if let texture = textures[image.path] { addImage(texture, image) }
        }
    }

    private func add(_ mesh: TriangleMesh, color base: UIColor, opacity: Float) {
        guard !mesh.isEmpty else { return }
        var descriptor = MeshDescriptor(name: "Room model")
        descriptor.positions = MeshBuffers.Positions(mesh.positions)
        descriptor.primitives = .triangles(mesh.indices)
        guard let resource = try? MeshResource.generate(from: [descriptor]) else { return }
        var material = UnlitMaterial(color: color(base))
        if opacity < 1 { material.blending = .transparent(opacity: .init(floatLiteral: opacity)) }
        content.addChild(ModelEntity(mesh: resource, materials: [material]))
    }

    /// A double-sided textured quad, like the AR screen draws pinned photos.
    private func addImage(_ texture: TextureResource, _ image: RoomModel.PlacedImage) {
        let w = image.width / 2
        let h = image.height / 2
        var descriptor = MeshDescriptor(name: "Room model image")
        descriptor.positions = MeshBuffers.Positions([
            SIMD3(-w, -h, 0.003), SIMD3(w, -h, 0.003), SIMD3(w, h, 0.003), SIMD3(-w, h, 0.003),
        ])
        // Bottom corners at v = 0, as in AR and the USDZ export.
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates([
            SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(0, 1),
        ])
        descriptor.primitives = .triangles([0, 1, 2, 0, 2, 3, 0, 2, 1, 0, 3, 2])
        var material = UnlitMaterial()
        material.color = .init(tint: .white, texture: .init(texture))
        guard let mesh = try? MeshResource.generate(from: [descriptor]) else { return }
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.transform = Transform(matrix: image.pose.matrix)
        content.addChild(entity)
    }

    // MARK: Camera

    private func moveCamera() {
        camera.look(at: orbit.target, from: orbit.position, relativeTo: nil)
    }

    private func addGestures() {
        let turn = UIPanGestureRecognizer(target: self, action: #selector(turn(_:)))
        turn.maximumNumberOfTouches = 1
        let move = UIPanGestureRecognizer(target: self, action: #selector(move(_:)))
        move.minimumNumberOfTouches = 2
        let zoom = UIPinchGestureRecognizer(target: self, action: #selector(zoom(_:)))
        let home = UITapGestureRecognizer(target: self, action: #selector(home(_:)))
        home.numberOfTapsRequired = 2
        for recognizer in [turn, move, zoom, home] as [UIGestureRecognizer] {
            recognizer.delegate = self
            view.addGestureRecognizer(recognizer)
        }
    }

    @objc private func turn(_ gesture: UIPanGestureRecognizer) {
        let delta = gesture.translation(in: view)
        gesture.setTranslation(.zero, in: view)
        let size = max(view.bounds.width, 1)
        orbit.rotate(dx: Float(delta.x / size) * .pi, dy: Float(delta.y / size) * .pi)
        moveCamera()
    }

    @objc private func move(_ gesture: UIPanGestureRecognizer) {
        let delta = gesture.translation(in: view)
        gesture.setTranslation(.zero, in: view)
        let size = max(view.bounds.height, 1)
        orbit.pan(dx: Float(delta.x / size), dy: Float(delta.y / size))
        moveCamera()
    }

    @objc private func zoom(_ gesture: UIPinchGestureRecognizer) {
        orbit.zoom(by: Float(gesture.scale))
        gesture.scale = 1
        moveCamera()
    }

    @objc private func home(_ gesture: UITapGestureRecognizer) { reset() }

    /// Pinching and moving with two fingers work together.
    func gestureRecognizer(_ first: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith second: UIGestureRecognizer)
        -> Bool
    {
        !(first is UITapGestureRecognizer || second is UITapGestureRecognizer)
    }
}

#if DEBUG
    /// A 4 × 3 m room with floor, three walls, a line and a marked area, for previews and layout checks.
    enum RoomModelFixture {
        static let room: Room = {
            var room = Room(project_id: UUID(), house_id: UUID(), name: "Sample Room")
            room.surfaces = [
                patch(at: SIMD3(0, 0, 0), turn: nil, width: 4, depth: 3, vertical: false),
                patch(at: SIMD3(0, 1.25, -1.5), turn: (.pi / 2, SIMD3(1, 0, 0)), width: 4, depth: 2.5, vertical: true),
                patch(at: SIMD3(-2, 1.25, 0), turn: (.pi / 2, SIMD3(0, 0, 1)), width: 2.5, depth: 3, vertical: true),
                patch(at: SIMD3(2, 1.25, 0), turn: (.pi / 2, SIMD3(0, 0, 1)), width: 2.5, depth: 3, vertical: true),
            ]
            return room
        }()
        static let drawings: [Annotation] = {
            var wall = matrix_identity_float4x4
            wall.columns.3 = SIMD4(-0.5, 1, -1.49, 1)
            let line = Annotation(
                room: room, kind: .line, pose: try! Pose(wall),
                points: [Point3(SIMD3(0, 0, 0)), Point3(SIMD3(0.4, 0.3, 0)), Point3(SIMD3(0.9, 0, 0))])
            var floor = simd_float4x4(simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0)))
            floor.columns.3 = SIMD4(0.8, 0.01, 0.5, 1)
            let area = Annotation(
                room: room, kind: .area, pose: try! Pose(floor),
                points: [
                    Point3(SIMD3(0, 0, 0)), Point3(SIMD3(0.8, 0, 0)), Point3(SIMD3(0.8, 0.6, 0)),
                    Point3(SIMD3(0, 0.6, 0)),
                ])
            return [line, area]
        }()
        private static func patch(
            at origin: SIMD3<Float>, turn: (Float, SIMD3<Float>)?, width: Float, depth: Float, vertical: Bool
        ) -> SurfacePatch {
            var matrix = turn.map { simd_float4x4(simd_quatf(angle: $0.0, axis: $0.1)) } ?? matrix_identity_float4x4
            matrix.columns.3 = SIMD4(origin, 1)
            let w = width / 2
            let d = depth / 2
            return SurfacePatch(
                id: UUID(), pose: try! Pose(matrix),
                vertices: [
                    Point3(SIMD3(-w, 0, -d)), Point3(SIMD3(w, 0, -d)), Point3(SIMD3(w, 0, d)), Point3(SIMD3(-w, 0, d)),
                ],
                vertical: vertical)
        }
    }

    #Preview {
        NavigationStack {
            RoomModelView(room: RoomModelFixture.room, drawings: RoomModelFixture.drawings)
        }
        .environmentObject(Store())
    }
#endif
