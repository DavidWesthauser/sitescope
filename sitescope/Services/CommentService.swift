import Foundation

/// The server side of comments: rows in `comments` and their files in the storage-bucket.
@MainActor protocol CommentBackend: RemoteFileStorage {
    /// The database sets the author and the time. Attachments are uploaded before, under `id`.
    func addComment(
        id: UUID, body: String?, imagePath: String?, audioPath: String?, on scope: AccessScope,
        replyingTo parent: UUID?
    ) async throws
    func deleteComment(_ id: UUID) async throws
}

/// Posts and deletes comments together with their photo and voice files, so no file is left without its comment.
@MainActor final class CommentService {
    private let remote: CommentBackend

    init(remote: CommentBackend) { self.remote = remote }

    /// The files go to the bucket first, named after the comment; if the comment can't be saved, they are removed
    /// again. `body` is already normalized.
    func post(
        _ body: String?, photo: Data?, voice: Data?, on scope: AccessScope, replyingTo parent: UUID?
    ) async throws {
        let id = UUID()
        var uploaded: [String] = []
        do {
            var paths: [CommentAttachment: String] = [:]
            for (kind, data) in [(CommentAttachment.photo, photo), (.voice, voice)] {
                guard let data else { continue }
                let path = StoragePaths.commentFile(scope, comment: id, kind: kind)
                try await remote.upload(path: path, data: data, type: kind.contentType, overwrite: false)
                uploaded.append(path)
                paths[kind] = path
            }
            try await remote.addComment(
                id: id, body: body, imagePath: paths[.photo], audioPath: paths[.voice], on: scope,
                replyingTo: parent)
        } catch {
            // The failure to post is what the user needs to see; a file that can't be removed only takes space.
            for path in uploaded { try? await remote.deleteFile(path: path) }
            throw error
        }
    }

    /// Removes the comment's files first: once the row is gone, only the responsible person could delete them.
    func delete(_ comment: Comment) async throws {
        for path in [comment.image_path, comment.audio_path].compactMap({ $0 }) {
            // A file that can't be removed must not keep the comment: deleting the row is what the user asked for.
            try? await remote.deleteFile(path: path)
        }
        try await remote.deleteComment(comment.id)
    }
}
