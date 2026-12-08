import XCTest

#if canImport(sitescopeCore)
    @testable import sitescopeCore
#else
    @testable import sitescope
#endif

/// A storage-bucket and comments table in memory.
@MainActor final class FakeFiles: CommentBackend {
    var files: [String: Data] = [:]
    var comments: [UUID] = []
    var downloads = 0
    var refuseComments = false

    func upload(path: String, data: Data, type: String, overwrite: Bool) async throws {
        if files[path] == nil || overwrite { files[path] = data }
    }
    func download(path: String) async throws -> Data? {
        downloads += 1
        return files[path]
    }
    func deleteFile(path: String) async throws { files[path] = nil }
    func addComment(
        id: UUID, body: String?, imagePath: String?, audioPath: String?, on scope: AccessScope,
        replyingTo parent: UUID?
    ) async throws {
        guard !refuseComments else { throw HTTPFailure(status: 403, message: "Not allowed.") }
        comments.append(id)
    }
    func deleteComment(_ id: UUID) async throws { comments.removeAll { $0 == id } }
}

@MainActor final class ImageServiceTests: XCTestCase {
    private let path = StoragePaths.projectImage(UUID())

    private func makeService() throws -> (ImageService, FakeFiles, LocalDataStore) {
        let storage = try LocalDataStore(fileURL: AppViewModelTests.temporaryFile())
        let files = FakeFiles()
        return (ImageService(storage: storage, files: files), files, storage)
    }

    func testImageIsDownloadedOncePerSessionAndKeptOnThePhone() async throws {
        let (service, files, storage) = try makeService()
        files.files[path] = Data("photo".utf8)
        let first = await service.image(at: path, online: true)
        let second = await service.image(at: path, online: true)
        XCTAssertEqual(first, Data("photo".utf8))
        XCTAssertEqual(second, Data("photo".utf8))
        XCTAssertEqual(files.downloads, 1)
        XCTAssertTrue(storage.hasAsset(path))
        service.downloadAgain()
        _ = await service.image(at: path, online: true)
        XCTAssertEqual(files.downloads, 2)
    }

    func testOfflineImageComesFromThePhonesCopy() async throws {
        let (service, files, storage) = try makeService()
        try storage.writeAsset(path: path, data: Data("kept".utf8))
        let image = await service.image(at: path, online: false)
        XCTAssertEqual(image, Data("kept".utf8))
        XCTAssertEqual(files.downloads, 0)
    }

    func testRemovedImageLeavesThePhoneAndTheBucket() async throws {
        let (service, files, storage) = try makeService()
        try await service.replace(at: path, with: Data("new".utf8))
        XCTAssertEqual(files.files[path], Data("new".utf8))
        try await service.remove(at: path)
        XCTAssertNil(files.files[path])
        XCTAssertFalse(storage.hasAsset(path))
        let image = await service.image(at: path, online: true)
        XCTAssertNil(image)
    }
}

@MainActor final class CommentServiceTests: XCTestCase {
    private let scope = AccessScope.project(Project(name: "Site"))

    func testCommentFilesAreRemovedWhenTheCommentCannotBeSaved() async throws {
        let remote = FakeFiles()
        remote.refuseComments = true
        let service = CommentService(remote: remote)
        do {
            try await service.post(
                "Look", photo: Data("jpeg".utf8), voice: Data("m4a".utf8), on: scope, replyingTo: nil)
            XCTFail("The refused comment must throw.")
        } catch {
            XCTAssertTrue(remote.files.isEmpty)
        }
    }

    func testDeletingACommentRemovesItsFiles() async throws {
        let remote = FakeFiles()
        let service = CommentService(remote: remote)
        try await service.post("Look", photo: Data("jpeg".utf8), voice: nil, on: scope, replyingTo: nil)
        let id = try XCTUnwrap(remote.comments.first)
        let path = try XCTUnwrap(remote.files.keys.first)
        let comment = Comment(
            id: id, author_id: UUID(), project_id: scope.project.id, body: "Look", image_path: path)
        try await service.delete(comment)
        XCTAssertTrue(remote.files.isEmpty)
        XCTAssertTrue(remote.comments.isEmpty)
    }
}
