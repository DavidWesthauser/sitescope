import RealityKit
import UIKit

/// The RealityKit side: a camera-less `ARView`, one entity per mesh, and an orbiting camera.
@MainActor final class Room3DScene: NSObject, UIGestureRecognizerDelegate {
    let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
    private let camera = PerspectiveCamera()
    private let content = AnchorEntity(world: .zero)
    private var model: RoomGeometry
    private var orbit: OrbitCamera
    private var textures: [String: TextureResource]

    init(model: RoomGeometry, textures: [String: TextureResource] = [:]) {
        self.model = model
        self.textures = textures
        orbit = OrbitCamera(framing: model.bounds ?? RoomGeometry.Bounds(lower: .zero, upper: .zero))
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

    func update(_ new: RoomGeometry, textures newTextures: [String: TextureResource]? = nil) {
        let texturesChanged = newTextures.map { Set($0.keys) != Set(textures.keys) } ?? false
        guard new != model || texturesChanged else { return }
        model = new
        if let newTextures { textures = newTextures }
        build()
    }

    func reset() {
        orbit = OrbitCamera(framing: model.bounds ?? RoomGeometry.Bounds(lower: .zero, upper: .zero))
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
        // The same colours as in AR.
        for (color, mesh) in model.drawings { add(mesh, color: color.uiColor, opacity: 1) }
        for image in model.images {
            if let texture = textures[image.path] { addImage(texture, image) }
        }
    }

    private func add(_ mesh: TriangleMesh, color base: UIColor, opacity: Float) {
        guard !mesh.isEmpty else { return }
        var descriptor = MeshDescriptor(name: "Room model")
        descriptor.positions = MeshBuffers.Positions(mesh.positions)
        descriptor.primitives = .triangles(mesh.indices)
        // A mesh RealityKit cannot build is left out of the model; the rest still shows.
        guard let resource = try? MeshResource.generate(from: [descriptor]) else { return }
        var material = UnlitMaterial(color: color(base))
        if opacity < 1 { material.blending = .transparent(opacity: .init(floatLiteral: opacity)) }
        content.addChild(ModelEntity(mesh: resource, materials: [material]))
    }

    /// A double-sided textured quad, like the AR screen draws pinned photos.
    private func addImage(_ texture: TextureResource, _ image: RoomGeometry.PlacedImage) {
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
        // A photo quad RealityKit cannot build is left out of the model; the rest still shows.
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
