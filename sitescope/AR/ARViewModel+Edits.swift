import RealityKit
import UIKit
import simd

/// Drawings as they are made, changed and deleted. Every change shows at once and saves itself; `undo` takes back the
/// changes made since the screen opened.
extension ARViewModel {
    enum Edit {
        case added(Drawing)
        case changed(from: Drawing)
        case deleted(Drawing)
    }

    /// A photo has to be picked before one can be placed.
    var needsPhoto: Bool { tool == .image && imageData == nil }
    var canUndo: Bool { !edits.isEmpty }

    /// From looking to drawing, without recognizing the room again.
    func startDrawing() {
        selected = nil
        tool = .line
        mode = .editing
        showSurfaceGuides = false
    }

    /// Turns what was just drawn into a drawing and saves it, or puts it in place of the one being moved. If that
    /// isn't possible, the draft stays on screen.
    func commitDraft() {
        guard !draft.isEmpty, !needsPhoto else { return }
        do {
            let repository = try requireRepository()
            let bytes = tool == .image ? imageData : nil
            let photo =
                bytes == nil
                ? nil : SpatialImage(path: StoragePaths.photo(room), width: imageWidth, height: imageHeight)
            var item = try makeAnnotation(kind: tool, image: photo)
            item.tint = color
            if let replacing {
                item.id = replacing.id
                item.color = replacing.color
                edits.append(.changed(from: replacing))
            } else {
                edits.append(.added(item))
            }
            replacing = nil
            if let photo, let draftImageTexture { imageTextures[photo.path] = draftImageTexture }
            clearDraft()
            show(item)
            if photo != nil {
                // The photo is placed; its size and turn are set on the placed one.
                clearDraftImage()
                tool = .line
                resumeCamera()
                selected = item
            }
            let room = room
            store {
                if let photo, let bytes { try await repository.uploadAsset(path: photo.path, data: bytes) }
                try await repository.saveDrawing(item, in: room)
            }
        } catch { report(error) }
    }

    /// Changes a saved drawing, such as its colour.
    func change(_ item: Drawing, _ edit: (inout Drawing) -> Void) {
        var changed = item
        edit(&changed)
        guard changed != item else { return }
        edits.append(.changed(from: item))
        show(changed)
        selected = changed
        save(changed)
    }
    /// Turns a placed photo a quarter counter-clockwise on its surface.
    func turnPhoto(_ item: Drawing) {
        let quarter = simd_float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1)))
        change(item) { drawing in
            // A turned valid pose stays valid; if rounding ever breaks that, the photo stays as it is.
            if let pose = try? Pose(drawing.pose.matrix * quarter) { drawing.pose = pose }
        }
    }
    func deleteDrawing(_ item: Drawing) {
        selected = nil
        edits.append(.deleted(item))
        remove(item)
    }
    /// Places the drawing anew: the next one drawn takes its place.
    func reposition(_ item: Drawing) {
        startDrawing()
        replacing = item
        clearDraft()
        tool = item.kind
        guard item.kind == .image else { return }
        let request = beginImageRequest(clearExisting: true)
        Task {
            defer { finishImageRequest(request) }
            do {
                try await restoreImageDraft(item, request: request)
            } catch {
                if imageRequestIsCurrent(request) { report(error) }
            }
        }
    }
    func cancelReposition() {
        replacing = nil
        cancelImageRequest()
        clearDraftImage()
        clearDraft()
        tool = .line
    }
    func undo() {
        selected = nil
        switch edits.popLast() {
        case .added(let item): remove(item)
        case .changed(let item), .deleted(let item):
            show(item)
            save(item)
        case nil: break
        }
    }

    // MARK: Showing and saving

    private func show(_ item: Drawing) {
        if let index = annotations.firstIndex(where: { $0.id == item.id }) {
            annotations[index] = item
        } else {
            annotations.append(item)
        }
        render(only: item)
    }
    private func remove(_ item: Drawing) {
        annotations.removeAll { $0.id == item.id }
        removeRendered(item.id)
        store { [weak self] in try await self?.requireRepository().deleteDrawing(item) }
    }
    private func save(_ item: Drawing) {
        let room = room
        store { [weak self] in try await self?.requireRepository().saveDrawing(item, in: room) }
    }
    /// Saves in the order of the changes. If one fails, the screen goes back to what is really stored.
    private func store(_ operation: @escaping @MainActor () async throws -> Void) {
        let previous = storing
        storing = Task {
            await previous?.value
            do { try await operation() } catch {
                report(error)
                await reloadDrawings()
            }
        }
    }
    private func reloadDrawings() async {
        do {
            await reload(try await requireRepository().loadAnnotations(of: room))
        } catch { report(error) }
    }

    // MARK: Picking

    /// The drawing at a point of the screen: the one whose lines run closest, within a fingertip.
    func drawing(at point: CGPoint) -> Drawing? {
        guard let alignment = localization.roomToSession, let camera = view.session.currentFrame?.camera else {
            return nil
        }
        let size = view.bounds.size
        guard size.width > 0, size.height > 0 else { return nil }
        let projection =
            camera.projectionMatrix(for: .portrait, viewportSize: size, zNear: 0.01, zFar: 100)
            * camera.viewMatrix(for: .portrait) * alignment.matrix
        let touch = SIMD2(Float(point.x), Float(point.y))
        var best: (item: Drawing, distance: Float)?
        for item in annotations {
            for path in RoomGeometry.paths(of: item) {
                let onScreen = path.compactMap { DrawingGeometry.project($0, viewProjection: projection) }
                    .map { $0 * SIMD2(Float(size.width), Float(size.height)) }
                let inside = item.kind == .image && DrawingGeometry.contains(onScreen, touch)
                let distance = inside ? 0 : DrawingGeometry.distance(from: touch, along: onScreen)
                if distance < best?.distance ?? 30 { best = (item, distance) }
            }
        }
        return best?.item
    }
}
