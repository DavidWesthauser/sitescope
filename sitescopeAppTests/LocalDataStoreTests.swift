import XCTest

#if canImport(sitescopeCore)
    @testable import sitescopeCore
#else
    @testable import sitescope
#endif

/// The phone's copy when something is wrong with it. The normal case, writing and reopening, is in `SyncTests`.
@MainActor final class LocalDataStoreTests: XCTestCase {
    /// A damaged file must not lock people out of the app, and must not be thrown away either: it may hold changes
    /// that never uploaded.
    func testDamagedFileIsKeptAsideAndTheAppStillOpens() async throws {
        let file = AppViewModelTests.temporaryFile()
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let damaged = Data(#"{"rooms":[{"id":"cut o"#.utf8)
        try damaged.write(to: file)

        let storage = try LocalDataStore(fileURL: file)
        XCTAssertTrue(storage.data.rooms.isEmpty)
        let room = Room(project_id: UUID(), house_id: UUID(), name: "Kitchen")
        try await storage.change { $0.rooms.append(room) }
        XCTAssertEqual(try LocalDataStore(fileURL: file).data.rooms.map(\.name), ["Kitchen"])

        let backup = try XCTUnwrap(
            FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .first { $0.lastPathComponent.hasPrefix("data-unreadable-") })
        XCTAssertEqual(try Data(contentsOf: backup), damaged)
    }

    /// Paths of photos and scans come from the server, so they must not lead out of the account's folder.
    func testFilesCannotBeWrittenOutsideTheAccountsFolder() throws {
        let storage = try LocalDataStore(fileURL: AppViewModelTests.temporaryFile())
        for path in ["../data.json", "a/../../data.json", "/tmp/evil", ""] {
            XCTAssertThrowsError(try storage.writeAsset(path: path, data: Data([1])), path)
        }
    }
}
