import Foundation

/// The files the image and comment services move to and from the storage-bucket.
@MainActor protocol RemoteFileStorage: AnyObject {
    func upload(path: String, data: Data, type: String, overwrite: Bool) async throws
    /// The file, or nil when there is none at that path.
    func download(path: String) async throws -> Data?
    /// Removes a file; one that is already gone counts as removed.
    func deleteFile(path: String) async throws
}

/// The images of projects, houses and rooms: one fixed file name per place (`StoragePaths`).
@MainActor protocol ImageStoring: AnyObject {
    /// The image as JPEG data, or nil if there is none.
    func image(at path: String, online: Bool) async -> Data?
    /// Uploads an image over the previous one and keeps it on the phone. Online only.
    func replace(at path: String, with jpeg: Data) async throws
    /// Removes an image from the bucket and the phone. Online only.
    func remove(at path: String) async throws
    /// Forgets which images were downloaded, so the next load downloads them again (pull to refresh).
    func downloadAgain()
}

/// Images on the phone and in the storage-bucket for one account. Images keep one name, so each is downloaded
/// fresh once per session (and after a refresh) and the phone's copy is used offline. A room image set on this
/// phone and not uploaded yet is always the phone's copy.
@MainActor final class ImageService: ImageStoring {
    private let storage: LocalDataStore
    private let files: RemoteFileStorage?
    /// Images downloaded fresh in this session.
    private var fresh = Set<String>()

    /// `files` is nil without a server (previews, tests): then only the phone's copy is used.
    init(storage: LocalDataStore, files: RemoteFileStorage?) {
        self.storage = storage
        self.files = files
    }

    func image(at path: String, online: Bool) async -> Data? {
        let waiting = storage.data.pendingAssets.contains(path)
        if online, !waiting, !fresh.contains(path), let files {
            fresh.insert(path)
            // A failed download is not an error to show: the phone's copy below is used instead.
            if let data = try? await files.download(path: path) {
                // If the phone can't keep a copy, the image still shows now and is downloaded again next session.
                try? storage.writeAsset(path: path, data: data)
                return data
            }
        }
        guard storage.hasAsset(path) else { return nil }
        // An unreadable copy shows as no image; the next download online replaces it.
        return try? storage.readAsset(path: path)
    }

    func replace(at path: String, with jpeg: Data) async throws {
        let files = try requireFiles()
        do {
            try await files.upload(path: path, data: jpeg, type: "image/jpeg", overwrite: true)
        } catch let failure as HTTPFailure where SyncService.readable(failure) != failure.message {
            throw AppError.message("Images can’t be stored online yet.")
        }
        try storage.writeAsset(path: path, data: jpeg)
        fresh.insert(path)
    }

    func remove(at path: String) async throws {
        try await requireFiles().deleteFile(path: path)
        try storage.removeAsset(path: path)
        try await storage.change { $0.pendingAssets.removeAll { $0 == path } }
        fresh.insert(path)
    }

    func downloadAgain() { fresh.removeAll() }

    private func requireFiles() throws -> RemoteFileStorage {
        guard let files else { throw AppError.message("Sign-in isn’t available in this build.") }
        return files
    }
}
