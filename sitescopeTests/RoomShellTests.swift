import XCTest
import simd

#if canImport(sitescopeCore)
    @testable import sitescopeCore
#else
    @testable import sitescope
#endif

/// Cleaning up a camera-only scan: walls that reach below the floor, one wall in fragments, a table.
final class RoomShellTests: XCTestCase {
    /// A horizontal patch at height `y` covering x 0…w, z 0…d.
    private func horizontal(y: Float, x: Float = 0, w: Float, d: Float) throws -> SurfacePatch {
        var pose = matrix_identity_float4x4
        pose.columns.3 = SIMD4(x, y, 0, 1)
        return SurfacePatch(
            id: UUID(), pose: try Pose(pose),
            vertices: [Point3(.zero), Point3(SIMD3(w, 0, 0)), Point3(SIMD3(w, 0, d)), Point3(SIMD3(0, 0, d))],
            vertical: false)
    }
    /// A wall in the plane z = 0 (normal +z) from x0 to x1 and y0 to y1.
    private func wall(x0: Float, x1: Float, y0: Float, y1: Float, z: Float = 0) throws -> SurfacePatch {
        // Plane-local x along +x, local y (normal) along +z, local z along -y.
        let matrix = simd_float4x4(
            columns: (SIMD4(1, 0, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, -1, 0, 0), SIMD4(x0, y1, z, 1)))
        return SurfacePatch(
            id: UUID(), pose: try Pose(matrix),
            vertices: [
                Point3(.zero), Point3(SIMD3(x1 - x0, 0, 0)), Point3(SIMD3(x1 - x0, 0, y1 - y0)),
                Point3(SIMD3(0, 0, y1 - y0)),
            ], vertical: true)
    }

    func testWallFragmentsBecomeOnePanelFromFloorToCeiling() throws {
        let floor = try horizontal(y: -1.3, w: 3, d: 3)
        let table = try horizontal(y: -0.55, x: 1, w: 0.8, d: 0.6)
        // One wall in two overlapping fragments; one reaches far below the floor, as without LiDAR.
        let left = try wall(x0: 0, x1: 1.6, y0: -2.6, y1: 1.2)
        let right = try wall(x0: 1.4, x1: 3, y0: -1.0, y1: 1.1, z: 0.05)
        let sliver = try wall(x0: 0, x1: 0.1, y0: -1, y1: 0, z: 2)
        let cleaned = RoomShell.clean([floor, table, left, right, sliver])

        let walls = cleaned.filter(\.vertical)
        XCTAssertEqual(walls.count, 1, "Fragments merge, the 10 cm sliver is dropped")
        let points = try XCTUnwrap(walls.first).worldVertices
        XCTAssertEqual(points.map(\.y).min() ?? 0, -1.3, accuracy: 0.001, "Stands on the floor, not below it")
        XCTAssertEqual(points.map(\.y).max() ?? 0, 1.2, accuracy: 0.001, "Up to the observed top")
        XCTAssertEqual(points.map(\.x).min() ?? 0, 0, accuracy: 0.001)
        XCTAssertEqual(points.map(\.x).max() ?? 0, 3, accuracy: 0.001)

        let floors = cleaned.filter { !$0.vertical && abs(RoomShell.level(of: $0) + 1.3) < 0.01 }
        XCTAssertEqual(floors.count, 1, "One floor surface")
        XCTAssertTrue(cleaned.contains(table), "The table stays as scanned")
        // The result still builds a model.
        XCTAssertFalse(RoomModel(surfaces: cleaned, drawings: []).isEmpty)
    }

    func testCeilingHeightStaysPlausible() throws {
        let floor = try horizontal(y: 0, w: 2, d: 2)
        let low = RoomShell.clean([floor, try wall(x0: 0, x1: 2, y0: 0, y1: 1)])
        XCTAssertEqual(low.filter(\.vertical).first?.worldVertices.map(\.y).max() ?? 0, 2.2, accuracy: 0.001)
        let high = RoomShell.clean([floor, try wall(x0: 0, x1: 2, y0: 0, y1: 6)])
        XCTAssertEqual(high.filter(\.vertical).first?.worldVertices.map(\.y).max() ?? 0, 3.2, accuracy: 0.001)
    }

    func testWithoutAFloorTheScanIsUnchanged() throws {
        let walls = [try wall(x0: 0, x1: 2, y0: 0, y1: 2)]
        XCTAssertEqual(RoomShell.clean(walls), walls)
    }

    func testPointsOffTheDetectedSurfaceAreRejected() throws {
        let floor = try horizontal(y: 0, w: 2, d: 2)
        // A drawing plane on that floor: z axis (the drawing normal) up.
        let plane = try Pose(
            simd_float4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, 0, -1, 0), SIMD4(0, 1, 0, 0), SIMD4(1, 0, 1, 1))))
        XCTAssertTrue(DrawingGeometry.isOnSurface(SIMD3(1, 0, 1), plane: plane, surfaces: [floor]))
        XCTAssertTrue(DrawingGeometry.isOnSurface(SIMD3(2.05, 0, 1), plane: plane, surfaces: [floor]), "Small margin")
        XCTAssertFalse(DrawingGeometry.isOnSurface(SIMD3(6, 0, 1), plane: plane, surfaces: [floor]), "Far beyond")
        // Nothing shares a plane placed by measured distance: no restriction.
        let other = try Pose(
            simd_float4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 1, 5, 1))))
        XCTAssertTrue(DrawingGeometry.isOnSurface(SIMD3(30, 1, 5), plane: other, surfaces: [floor]))
    }

    func testDetailLevelBars() {
        XCTAssertEqual(ScanProgress.detailLevel(featureCount: 5), 0)
        XCTAssertEqual(ScanProgress.detailLevel(featureCount: 20), 1)
        XCTAssertEqual(ScanProgress.detailLevel(featureCount: 130), 3)
        XCTAssertEqual(ScanProgress.detailLevel(featureCount: 900), 4)
    }
}

final class ScanChecklistTests: XCTestCase {
    func testFloorAndWallsAreCountedStrictly() throws {
        func patch(_ pose: simd_float4x4, w: Float, d: Float, vertical: Bool) throws -> SurfacePatch {
            SurfacePatch(
                id: UUID(), pose: try Pose(pose),
                vertices: [Point3(.zero), Point3(SIMD3(w, 0, 0)), Point3(SIMD3(w, 0, d)), Point3(SIMD3(0, 0, d))],
                vertical: vertical)
        }
        // Walls facing +z, +x and -z (plane-local y is the normal).
        func wall(normal: SIMD3<Float>, at origin: SIMD3<Float>, width: Float) throws -> SurfacePatch {
            let along = SIMD3<Float>(-normal.z, 0, normal.x)
            let m = simd_float4x4(
                columns: (
                    SIMD4(along, 0), SIMD4(normal, 0), SIMD4(simd_cross(along, normal), 0), SIMD4(origin, 1)
                ))
            return try patch(m, w: width, d: 2, vertical: true)
        }
        let smallFloor = try patch(matrix_identity_float4x4, w: 1, d: 1, vertical: false)
        let partial = ScanChecklist(surfaces: [smallFloor])
        XCTAssertFalse(partial.floor, "1 m² of floor is not enough yet")
        XCTAssertEqual(partial.floorProgress, 0.5, accuracy: 0.001)
        let floor = try patch(matrix_identity_float4x4, w: 1.5, d: 1.5, vertical: false)
        let walls = [
            try wall(normal: SIMD3(0, 0, 1), at: .zero, width: 2),
            // A second fragment of the same wall counts once.
            // (Along a +z wall is -x: the first spans x 0…-2, this one -1.8…-2.8.)
            try wall(normal: SIMD3(0, 0, 1), at: SIMD3(-1.8, 0, 0.03), width: 1),
            try wall(normal: SIMD3(1, 0, 0), at: SIMD3(0, 0, 3), width: 2),
            // A door frame is not a wall.
            try wall(normal: SIMD3(0, 0, -1), at: SIMD3(2, 0, 3), width: 0.3),
        ]
        var list = ScanChecklist(surfaces: [floor] + walls)
        XCTAssertTrue(list.floor)
        XCTAssertEqual(list.walls, 2)
        XCTAssertEqual(list.wallProgress, 0.3, accuracy: 0.001, "The door frame is the best unfinished wall")
        XCTAssertFalse(list.complete)
        // A wide wall seen only 1 m high doesn't count yet: sweep up first.
        let low = try patch(
            simd_float4x4(
                columns: (SIMD4(-1, 0, 0, 0), SIMD4(0, 0, -1, 0), SIMD4(0, -1, 0, 0), SIMD4(2, 1, 5, 1))),
            w: 2, d: 1, vertical: true)
        XCTAssertEqual(ScanChecklist(surfaces: [floor] + walls + [low]).walls, 2)
        list = ScanChecklist(
            surfaces: [floor] + walls + [try wall(normal: SIMD3(0, 0, -1), at: SIMD3(2, 0, 3), width: 1.5)])
        XCTAssertEqual(list.walls, 3)
        XCTAssertTrue(list.complete)
    }
}
