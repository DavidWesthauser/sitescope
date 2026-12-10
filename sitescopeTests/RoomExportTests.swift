import XCTest
import simd

#if canImport(sitescopeCore)
    @testable import sitescopeCore
#else
    @testable import sitescope
#endif

/// The 3D export (USDZ and OBJ) of a small room: one floor, one wall, a line and a photo.
final class RoomExportTests: XCTestCase {
    private func model() throws -> RoomGeometry {
        let floor = SurfacePatch(
            id: UUID(), pose: .identity,
            vertices: [Point3(.zero), Point3(SIMD3(2, 0, 0)), Point3(SIMD3(2, 0, 2)), Point3(SIMD3(0, 0, 2))],
            vertical: false)
        let wallPose = try Pose(simd_float4x4(simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0))))
        let wall = SurfacePatch(
            id: UUID(), pose: wallPose,
            vertices: [Point3(.zero), Point3(SIMD3(2, 0, 0)), Point3(SIMD3(2, 0, 2.4)), Point3(SIMD3(0, 0, 2.4))],
            vertical: true)
        let room = Room(project_id: UUID(), house_id: UUID(), name: "Export")
        let line = Drawing(
            room: room, kind: .line, pose: .identity, points: [Point3(SIMD3(0, 1, 0)), Point3(SIMD3(1, 1, 0))])
        var photo = Drawing(room: room, kind: .image, pose: .identity)
        photo.image = SpatialImage(path: "p/photo.png", width: 0.4, height: 0.3)
        return RoomGeometry(surfaces: [floor, wall], drawings: [line, photo])
    }

    func testObjListsEveryPartWithItsMaterial() throws {
        let model = try model()
        let (obj, mtl) = RoomExport.obj(model)
        let vertices = obj.split(separator: "\n").filter { $0.hasPrefix("v ") }.count
        let faces = obj.split(separator: "\n").filter { $0.hasPrefix("f ") }.count
        let parts = [model.floors, model.walls, model.edges, try XCTUnwrap(model.drawings[.cyan])]
        XCTAssertEqual(vertices, parts.map(\.positions.count).reduce(0, +))
        XCTAssertEqual(faces, parts.map(\.indices.count).reduce(0, +) / 3)
        XCTAssertTrue(obj.contains("mtllib room.mtl"))
        for name in ["Floor", "Wall", "Edge", "Drawing"] {
            XCTAssertTrue(obj.contains("usemtl \(name)"))
            XCTAssertTrue(mtl.contains("newmtl \(name)"))
        }
        // Face indices are 1-based and never point past the vertices.
        let highest = obj.split(separator: "\n").filter { $0.hasPrefix("f ") }
            .flatMap { $0.split(separator: " ").dropFirst().compactMap { Int($0) } }.max()
        XCTAssertEqual(highest, vertices)
    }

    func testUsdaHasTheMeshesAndATexturedPhoto() throws {
        let text = RoomExport.usda(try model(), textures: ["textures/photo0.png"])
        XCTAssertTrue(text.hasPrefix("#usda 1.0"))
        for name in ["Floor", "Wall", "Edge", "Drawing", "Photo0"] {
            XCTAssertTrue(text.contains("def Mesh \"\(name)\""), name)
            XCTAssertTrue(text.contains("def Material \"\(name)\""), name)
        }
        XCTAssertTrue(text.contains("asset inputs:file = @textures/photo0.png@"))
        // No photo without its texture.
        XCTAssertFalse(RoomExport.usda(try model(), textures: [nil]).contains("Photo0"))
    }

    func testUsdzIsAnAlignedStoredZipWithTheLayerFirst() throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4, 5])
        let archive = RoomExport.usdz(try model(), images: [png])
        // Walk the local headers: names, 64-byte aligned data and matching CRCs.
        var offset = 0
        var names: [String] = []
        while archive.count >= offset + 4, read32(archive, offset) == 0x0403_4b50 {
            let crc = read32(archive, offset + 14)
            let size = Int(read32(archive, offset + 18))
            let nameLength = Int(read16(archive, offset + 26))
            let extraLength = Int(read16(archive, offset + 28))
            names.append(String(decoding: archive[(offset + 30)..<(offset + 30 + nameLength)], as: UTF8.self))
            let start = offset + 30 + nameLength + extraLength
            XCTAssertEqual(start % 64, 0, names.last ?? "")
            XCTAssertEqual(StoredZip.crc32(archive[start..<(start + size)]), crc)
            offset = start + size
        }
        XCTAssertEqual(names, ["room.usda", "textures/photo0.png"])
        XCTAssertEqual(read32(archive, archive.count - 22), 0x0605_4b50, "End of central directory")
    }

    func testCrcMatchesTheKnownValue() {
        XCTAssertEqual(StoredZip.crc32(Data("123456789".utf8)), 0xCBF4_3926)
    }

    private func read16(_ data: Data, _ at: Int) -> UInt16 {
        UInt16(data[data.startIndex + at]) | UInt16(data[data.startIndex + at + 1]) << 8
    }
    private func read32(_ data: Data, _ at: Int) -> UInt32 {
        UInt32(read16(data, at)) | UInt32(read16(data, at + 2)) << 16
    }
}
