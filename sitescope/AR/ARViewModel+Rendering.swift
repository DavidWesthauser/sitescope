import ARKit
import RealityKit
import UIKit
import simd

/// RealityKit entities for saved instructions and the draft preview. Every overlay is unlit.
extension ARViewModel {
    func clearVisuals() {
        for anchor in [content, preview].compactMap({ $0 }) { view.scene.removeAnchor(anchor) }
        content = nil
        preview = nil
    }
    private func dot(_ position: SIMD3<Float>, color: UIColor, radius: Float = 0.035) -> ModelEntity {
        // Unlit like every other overlay: readable in any room lighting and no lighting cost.
        let model = ModelEntity(mesh: .generateSphere(radius: radius), materials: [UnlitMaterial(color: color)])
        model.position = position
        return model
    }
    private func label(_ text: String, at point: SIMD3<Float>, color: UIColor) -> ModelEntity {
        // Text length is capped because glyph mesh generation cost grows with every character.
        let mesh = MeshResource.generateText(
            String(text.prefix(240)), extrusionDepth: 0.001, font: .systemFont(ofSize: 0.045),
            containerFrame: CGRect(x: 0, y: 0, width: 0.7, height: 0.6), alignment: .left,
            lineBreakMode: .byWordWrapping)
        let model = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: color)])
        model.position = point + SIMD3(0.05, 0.04, 0)
        return model
    }
    /// Rebuilds the draft preview. Throttled calls run at most 30 times per second; mid-stroke they re-mesh only
    /// the live stroke, because finished strokes do not change while the finger moves.
    func renderDraft(throttled: Bool = false) {
        let now = CACurrentMediaTime()
        if throttled && now - lastDraftRender < 1.0 / 30 { return }
        lastDraftRender = now
        // Mid-stroke, finished strokes are unchanged: only re-mesh the stroke under the finger.
        if throttled, tool == .line, let preview, lineDraft.isDrawing, let live = lineDraft.strokes.last {
            preview.findEntity(named: "live")?.removeFromParent()
            addSmoothStroke(
                live, normal: drawingPlane?.matrix.columns.2.xyz ?? SIMD3(0, 0, 1), to: preview, color: color.uiColor,
                name: "live")
            return
        }
        if let preview { view.scene.removeAnchor(preview) }
        preview = nil
        guard let alignment = localization.roomToSession, let first = draft.first else { return }
        let anchor = AnchorEntity(world: alignment.matrix)
        switch tool {
        case .line:
            for (index, path) in lineDraft.strokes.enumerated() where path.count >= 2 {
                let live = lineDraft.isDrawing && index == lineDraft.strokes.count - 1
                addSmoothStroke(
                    path, normal: drawingPlane?.matrix.columns.2.xyz ?? SIMD3(0, 0, 1), to: anchor,
                    color: color.uiColor, name: live ? "live" : "")
            }
        case .area:
            for (a, b) in zip(draft, draft.dropFirst()) {
                addSegment(a.vector, b.vector, to: anchor, color: color.uiColor)
            }
            if draft.count >= 3, let last = draft.last {
                addSegment(last.vector, first.vector, to: anchor, color: color.uiColor)
            }
        case .image:
            if let texture = draftImageTexture {
                let root = Entity()
                var pose = drawingPlane?.matrix ?? matrix_identity_float4x4
                pose.columns.3 = SIMD4(first.vector, 1)
                root.transform = Transform(matrix: pose)
                addImage(texture, width: imageWidth, height: imageHeight, to: root)
                anchor.addChild(root)
            }
        case .arrow:
            if let last = draft.last, draft.count >= 2 {
                addArrow(
                    first.vector, last.vector, normal: drawingPlane?.matrix.columns.2.xyz ?? SIMD3(0, 0, 1), to: anchor,
                    color: color.uiColor)
            }
        case .marker: anchor.addChild(dot(first.vector, color: color.uiColor, radius: 0.025))
        case .text:
            let text = Entity()
            var pose = drawingPlane?.matrix ?? matrix_identity_float4x4
            pose.columns.3 = SIMD4(first.vector, 1)
            text.transform = Transform(matrix: pose)
            text.addChild(label("Text", at: .zero, color: color.uiColor))
            anchor.addChild(text)
        }
        preview = anchor
        view.scene.addAnchor(anchor)
    }
    func render() {
        guard !stopped else { return }
        if let content { view.scene.removeAnchor(content) }
        content = nil
        guard let alignment = localization.roomToSession else { return }
        // Building the meshes is expensive. Re-attach the last build when nothing changed,
        // so recovering tracking does not hitch at the moment drawings reappear.
        let key = RenderedContent.Key(annotations: annotations, textures: Set(imageTextures.keys), alignment: alignment)
        if let renderedContent, renderedContent.key == key {
            content = renderedContent.anchor
            renderedContent.anchor.isEnabled = !waitingForRoom
            view.scene.addAnchor(renderedContent.anchor)
            updateSelectionFrame()
            return
        }
        let anchor = AnchorEntity(world: alignment.matrix)
        for item in annotations { anchor.addChild(entity(for: item)) }
        content = anchor
        view.scene.addAnchor(anchor)
        anchor.isEnabled = !waitingForRoom
        renderedContent = RenderedContent(key: key, anchor: anchor)
        updateSelectionFrame()
    }
    /// A white frame around the selected drawing.
    func updateSelectionFrame() {
        selectionFrame?.removeFromParent()
        selectionFrame = nil
        guard let selected, let drawing = content?.findEntity(named: selected.id.uuidString) else { return }
        let roomToDrawing = simd_inverse(selected.pose.matrix)
        let points = RoomGeometry.paths(of: selected).joined().map { (roomToDrawing * SIMD4($0, 1)).xyz }
        guard let first = points.first else { return }
        let low = points.reduce(first, simd_min) - 0.03
        let high = points.reduce(first, simd_max) + 0.03
        let corners = [
            SIMD3(low.x, low.y, 0), SIMD3(high.x, low.y, 0), SIMD3(high.x, high.y, 0), SIMD3(low.x, high.y, 0),
        ]
        let frame = Entity()
        for (index, corner) in corners.enumerated() {
            addSegment(corner, corners[(index + 1) % 4], to: frame, color: .white, thickness: 0.004)
            frame.addChild(dot(corner, color: .white, radius: 0.008))
        }
        drawing.addChild(frame)
        selectionFrame = frame
    }
    /// Shows one drawing that is new or changed, without building the others again.
    func render(only item: Drawing) {
        guard let content, let alignment = localization.roomToSession else { return render() }
        content.findEntity(named: item.id.uuidString)?.removeFromParent()
        content.addChild(entity(for: item))
        rememberContent(content, alignment: alignment)
        updateSelectionFrame()
    }
    func removeRendered(_ id: UUID) {
        guard let content, let alignment = localization.roomToSession else { return }
        content.findEntity(named: id.uuidString)?.removeFromParent()
        rememberContent(content, alignment: alignment)
    }
    private func rememberContent(_ anchor: AnchorEntity, alignment: Pose) {
        renderedContent = RenderedContent(
            key: .init(annotations: annotations, textures: Set(imageTextures.keys), alignment: alignment),
            anchor: anchor)
    }
    private func entity(for item: Drawing) -> Entity {
        let root = Entity()
        root.name = item.id.uuidString
        root.transform = Transform(matrix: item.pose.matrix)
        let color = item.tint.uiColor
        if item.kind == .marker { root.addChild(dot(.zero, color: color, radius: 0.025)) }
        let p = item.points.map(\.vector)
        if item.kind == .arrow, let first = p.first, let last = p.last, p.count >= 2 {
            addArrow(first, last, normal: SIMD3(0, 0, 1), to: root, color: color)
        } else if item.kind == .image, let image = item.image {
            if let texture = imageTextures[image.path] {
                addImage(texture, width: image.width, height: image.height, to: root)
            } else {
                // Loading or over the texture budget.
                addImageOutline(width: image.width, height: image.height, to: root, color: color)
            }
        } else if item.kind == .line {
            for path in item.strokes ?? [item.points] {
                addSmoothStroke(path, normal: SIMD3(0, 0, 1), to: root, color: color)
            }
        } else if item.kind == .area, let first = p.first, let last = p.last {
            for (a, b) in zip(p, p.dropFirst()) { addSegment(a, b, to: root, color: color) }
            addSegment(last, first, to: root, color: color)
        }
        return root
    }
    private func addSegment(
        _ a: SIMD3<Float>, _ b: SIMD3<Float>, to entity: Entity, color: UIColor, thickness: Float = 0.008
    ) {
        let length = simd_distance(a, b)
        guard length > 0.002 else { return }
        let segment = ModelEntity(
            mesh: .generateBox(size: SIMD3(thickness, thickness, length)), materials: [UnlitMaterial(color: color)])
        segment.position = (a + b) / 2
        segment.orientation = simd_quatf(from: SIMD3(0, 0, 1), to: (b - a) / length)
        entity.addChild(segment)
    }
    /// Sweeps a tube along the smoothed path (`TubeMesh.stroke`, shared with the 3D view).
    private func addSmoothStroke(
        _ controls: [Point3], normal: SIMD3<Float>, to entity: Entity, color: UIColor, name: String = ""
    ) {
        guard let tube = TubeMesh.stroke(controls, normal: normal) else { return }
        var descriptor = MeshDescriptor(name: "Smooth independent stroke")
        descriptor.positions = MeshBuffers.Positions(tube.positions)
        descriptor.primitives = .triangles(tube.indices)
        // A mesh RealityKit cannot build is not drawn; the drawing stays saved and in the list.
        if let mesh = try? MeshResource.generate(from: [descriptor]) {
            let model = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: color)])
            model.name = name
            entity.addChild(model)
        }
    }
    private func addImageOutline(width: Float, height: Float, to entity: Entity, color: UIColor) {
        let w = width / 2
        let h = height / 2
        let corners = [SIMD3<Float>(-w, -h, 0.002), SIMD3(w, -h, 0.002), SIMD3(w, h, 0.002), SIMD3(-w, h, 0.002)]
        for (a, b) in zip(corners, corners.dropFirst() + [corners[0]]) {
            addSegment(a, b, to: entity, color: color, thickness: 0.006)
        }
    }
    /// Double-sided textured quad: both windings are indexed so the image stays visible from behind.
    private func addImage(_ texture: TextureResource, width: Float, height: Float, to entity: Entity) {
        var descriptor = MeshDescriptor(name: "Spatial image")
        descriptor.positions = MeshBuffers.Positions([
            SIMD3(-width / 2, -height / 2, 0.002), SIMD3(width / 2, -height / 2, 0.002),
            SIMD3(width / 2, height / 2, 0.002), SIMD3(-width / 2, height / 2, 0.002),
        ])
        // Texture v runs up, as in USD: the bottom corners get v = 0, so the photo stands upright (matches the export).
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates([
            SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(0, 1),
        ])
        descriptor.primitives = .triangles([0, 1, 2, 0, 2, 3, 0, 2, 1, 0, 3, 2])
        var material = UnlitMaterial()
        material.color = .init(tint: .white, texture: .init(texture))
        material.blending = .transparent(opacity: .init(floatLiteral: 1))
        // A mesh RealityKit cannot build is not drawn; the drawing stays saved and in the list.
        if let mesh = try? MeshResource.generate(from: [descriptor]) {
            entity.addChild(ModelEntity(mesh: mesh, materials: [material]))
        }
    }
    /// Shaft plus triangular head. If the arrow is parallel to the normal, the cross product degenerates, so a
    /// fixed fallback normal is used.
    private func addArrow(
        _ tail: SIMD3<Float>, _ tip: SIMD3<Float>, normal: SIMD3<Float>, to entity: Entity, color: UIColor
    ) {
        let delta = tip - tail
        let normal = simd_length(simd_cross(normal, delta)) < 0.001 ? SIMD3<Float>(0, 1, 0) : normal
        guard let arrow = DrawingGeometry.arrow(tail: tail, tip: tip, normal: normal) else { return }
        let base = (arrow.left + arrow.right) / 2
        addSegment(tail, base, to: entity, color: color, thickness: 0.012)
        var descriptor = MeshDescriptor(name: "Arrowhead")
        descriptor.positions = MeshBuffers.Positions([arrow.tip, arrow.left, arrow.right])
        descriptor.primitives = .triangles([0, 1, 2, 0, 2, 1])
        // A mesh RealityKit cannot build is not drawn; the drawing stays saved and in the list.
        if let mesh = try? MeshResource.generate(from: [descriptor]) {
            entity.addChild(ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: color)]))
        }
    }
}
