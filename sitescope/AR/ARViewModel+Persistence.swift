import ARKit
import RealityKit
import UIKit

/// Saving the room map and loading saved instructions and their image textures.
extension ARViewModel {
    // MARK: What the screen asks for

    /// Closing now would lose something.
    var hasUnsavedWork: Bool { mode == .mapping || !draft.isEmpty || replacing != nil }
    /// A photo has to be picked before the drawing can be saved.
    var needsPhoto: Bool { tool == .image && imageData == nil }

    /// Saves the draft, with its photo, as a new drawing or in place of the one being repositioned.
    func saveDrawing() async {
        guard !needsPhoto else { return }
        saving = true
        defer { saving = false }
        do {
            let repository = try requireRepository()
            let photo =
                tool == .image
                ? SpatialImage(path: StoragePaths.photo(room), width: imageWidth, height: imageHeight) : nil
            var item = try makeAnnotation(kind: tool, image: photo)
            if let photo, let imageData {
                try await repository.uploadAsset(path: photo.path, data: imageData)
            }
            if let replacing { item.id = replacing.id }
            try await repository.saveDrawing(item, in: room)
            replacing = nil
            clearDraft()
            resumeCamera()
            await reloadDrawings()
        } catch { report(error) }
    }
    func deleteDrawing(_ item: Drawing) async {
        do {
            try await requireRepository().deleteDrawing(item)
            await reloadDrawings()
        } catch { report(error) }
    }
    /// Starts placing the drawing again; saving replaces it under the same id.
    func reposition(_ item: Drawing) {
        guard draft.isEmpty else {
            report("Save or clear your current drawing before repositioning another one.")
            return
        }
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
    /// Saves the scan and goes on to drawing in it.
    func saveRoom() async {
        saving = true
        defer { saving = false }
        do {
            beginEditing(try await saveMap())
        } catch MapSaveTransaction.Failure.savedSessionChanged {
            report(MapSaveTransaction.Failure.savedSessionChanged)
        } catch {
            report(
                "Couldn't finish saving. Keep this session open to retry, or reopen the room to check its saved state. \(error.localizedDescription)"
            )
        }
    }
    private func reloadDrawings() async {
        do {
            await reload(try await requireRepository().loadAnnotations(of: room))
        } catch { report(error) }
    }

    // MARK: Loading and publishing

    func reload(_ items: [Drawing]) async {
        guard !stopped else { return }
        annotations = items
        await loadImageTextures()
        if !stopped { render() }
    }
    /// Textures are capped at `maximumImageTextures`; the rest stay as outlines (`hiddenImageCount`). Each call gets a
    /// generation token so results from a superseded load are dropped instead of written into the new one.
    func loadImageTextures() async {
        guard !stopped, !Task.isCancelled else { return }
        let generation = UUID()
        imageLoadGeneration = generation
        let validPaths = Set(annotations.compactMap { $0.image?.path })
        imageTextures = imageTextures.filter { validPaths.contains($0.key) }
        if localization.state == .aligned { render() }
        let budget = max(0, Self.maximumImageTextures - imageTextures.count)
        let pending = validPaths.filter { imageTextures[$0] == nil }.sorted()
        let missing = Array(pending.prefix(budget))
        hiddenImageCount = pending.count - missing.count
        guard !missing.isEmpty, !stopped, !Task.isCancelled else {
            loadingSavedImages = false
            return
        }
        loadingSavedImages = true
        defer { if imageLoadGeneration == generation { loadingSavedImages = false } }
        for path in missing {
            guard imageLoadGeneration == generation, !stopped, !Task.isCancelled else { return }
            do {
                let data = try await requireRepository().downloadAsset(path: path)
                guard imageLoadGeneration == generation, !stopped, !Task.isCancelled else { return }
                let texture = try await SpatialImageAsset.loadTexture(data)
                guard imageLoadGeneration == generation, !stopped, !Task.isCancelled else { return }
                imageTextures[path] = texture
            } catch {
                guard imageLoadGeneration == generation, !stopped, !Task.isCancelled else { return }
                self.report(
                    "A saved image could not be loaded. Its task remains available in the list. \(error.localizedDescription)"
                )
            }
        }
    }
    /// Publishes the room map. The map is captured once and kept in `mapSave`, so a retry after a failed upload
    /// reuses the same snapshot. Each step checks `generation`, so an interrupted or restarted session never publishes a stale map.
    private func saveMap() async throws -> Room {
        let repository = try requireRepository()
        let generation = mapSave.generation
        guard mode == .mapping, running, !stopped, !interrupted, trackingNormal else {
            throw AppError.message("The scan is paused. Recover tracking before saving the room.")
        }
        if let publication = mapSave.publication {
            try await repository.publishRoom(publication)
            return try finishMapPublication(publication, generation: generation)
        }
        // The checks advise; saving needs only what ARKit needs for a map (the user decides when the room is done).
        guard scan.canSave else {
            throw AppError.message("Hold the iPhone steady on a scanned area until tracking is normal, then try again.")
        }
        if mapSave.data == nil {
            let guide: String?
            if saveScanGuide {
                guard let buffer = view.session.currentFrame?.capturedImage,
                    let encoded = await ScanGuideImage.capture(buffer)
                else {
                    throw AppError.message(
                        "Couldn't capture the optional scan-view photo. Hold the camera steady and retry, or turn it off in Scan options."
                    )
                }
                try mapSave.validate(generation)
                guide = encoded
            } else {
                guide = nil
            }
            let map: ARWorldMap = try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<WorldMapHandoff, Error>) in
                view.session.getCurrentWorldMap { map, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let map {
                        continuation.resume(returning: WorldMapHandoff(map: map))
                    } else {
                        continuation.resume(throwing: AppError.message("ARKit could not produce a map."))
                    }
                }
            }.map
            try mapSave.validate(generation)
            guard map.anchors.contains(where: { $0.name == sentinelName }) else {
                throw AppError.message("Room anchor missing from map. Restart mapping.")
            }
            let data = try NSKeyedArchiver.archivedData(withRootObject: map, requiringSecureCoding: true)
            try mapSave.capture(data, generation: generation, guide: guide)
            savedMap = map
        }
        guard trackingNormal, mapped, let data = mapSave.data else {
            throw AppError.message("Tracking changed while saving. Recheck the room and retry.")
        }
        let mapPath = StoragePaths.scan(room)
        var updated = room
        updated.map_path = mapPath
        updated.scan_guide_jpeg = mapSave.guide
        updated.surfaces = detectedSurfaces.values.sorted { $0.id.uuidString < $1.id.uuidString }
        try await repository.uploadAsset(path: mapPath, data: data)
        try mapSave.validate(generation)
        // An interrupted/restarted session must never publish or reuse its predecessor's snapshot.
        try mapSave.stage(updated, generation: generation)
        try await repository.publishRoom(updated)
        return try finishMapPublication(updated, generation: generation)
    }

    /// The room was saved, but the live session no longer matches it, so it is demoted to walkthrough and AR is paused.
    /// The error is still thrown so the UI shows why.
    private func finishMapPublication(_ published: Room, generation: UUID) throws -> Room {
        do { try mapSave.validateCompletion(generation) } catch {
            // Persistence succeeded, but identity alignment belongs to the previous AR session.
            room = published
            mode = .walkthrough
            running = false
            ready = false
            savedMap = nil
            cancelViewCapture()
            view.session.pause()
            localization.lose()
            clearVisuals()
            clearSurfaces()
            guidance = error.localizedDescription
            throw error
        }
        return published
    }

    /// Continue drawing immediately in the same verified manager session, without relocalizing.
    func beginEditing(_ savedRoom: Room) {
        room = savedRoom
        mode = .editing
        removeScanGuides()
        showSurfaceGuides = false
        scannedThisSession = true
        localization.propose(.identity)
        localization.confirm(normalTracking: trackingNormal)
        render()
        refreshSurfaceVisuals()
        guidance = "Draw on detected surfaces. Drag for a line, or tap corners for an area."
    }
}

/// ARKit hands a freshly created map to exactly one callback; nothing else holds or mutates it,
/// so moving it to the main actor is safe even though `ARWorldMap` is not `Sendable`.
private struct WorldMapHandoff: @unchecked Sendable { let map: ARWorldMap }
