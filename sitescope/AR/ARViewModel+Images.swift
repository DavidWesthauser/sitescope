import Foundation
import UIKit

/// The draft image: picking, loading and restoring it. Each load is a request; a newer one replaces it, and a
/// replaced request neither changes the draft nor reports its errors.
extension ARViewModel {
    func beginImageRequest(clearExisting: Bool = false) -> UUID {
        draftImageRequest.cancel()
        // begin() cannot return nil here: cancel() has just cleared the active request.
        let request = draftImageRequest.begin()!
        imageLoading = true
        if clearExisting { clearDraftImage() }
        return request
    }
    func clearDraftImage() {
        imageData = nil
        draftImage = nil
        draftImageTexture = nil
        renderDraft()
    }
    func imageRequestIsCurrent(_ request: UUID) -> Bool { !stopped && draftImageRequest.accepts(request) }
    func finishImageRequest(_ request: UUID) { if draftImageRequest.finish(request) { imageLoading = false } }
    func cancelImageRequest() {
        draftImageRequest.cancel()
        imageLoading = false
    }
    func setImage(_ data: Data, request: UUID? = nil) async throws {
        if let request, !imageRequestIsCurrent(request) { throw CancellationError() }
        let asset = try await SpatialImageAsset.prepare(data)
        guard !stopped, request.map(imageRequestIsCurrent) ?? true else { throw CancellationError() }
        imageData = asset.data
        draftImage = asset.image
        draftImageTexture = asset.texture
        imageWidth = min(0.4, 3 / Float(asset.image.size.height / asset.image.size.width))
        renderDraft()
    }
    func restoreImageDraft(_ item: Drawing, request: UUID) async throws {
        guard let image = item.image else { return }
        let data = try await requireRepository().downloadAsset(path: image.path)
        try await setImage(data, request: request)
        guard imageRequestIsCurrent(request) else { throw CancellationError() }
        imageWidth = image.width
    }
    /// Loads an image the user picked and makes it the draft.
    func placeImage(_ load: @escaping @MainActor () async throws -> Data) {
        let request = beginImageRequest()
        Task {
            defer { finishImageRequest(request) }
            do {
                try await setImage(load(), request: request)
            } catch {
                if imageRequestIsCurrent(request) { report(error) }
            }
        }
    }
    /// Loads an image file chosen in the Files app and makes it the draft.
    func placeImage(fromFile url: URL) {
        placeImage { try Self.readImportedFile(url) }
    }
    /// Files from the Files app are outside the app's sandbox and only readable while access is granted.
    private static func readImportedFile(_ url: URL) throws -> Data {
        guard url.startAccessingSecurityScopedResource() else {
            throw AppError.message("Cannot read selected file.")
        }
        defer { url.stopAccessingSecurityScopedResource() }
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }
}
