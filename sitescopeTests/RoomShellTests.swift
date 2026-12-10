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
        XCTAssertFalse(RoomGeometry(surfaces: cleaned, drawings: []).isEmpty)
    }

    func testCeilingHeightStaysPlausible() throws {
        let floor = try horizontal(y: 0, w: 2, d: 2)
        let low = RoomShell.clean([floor, try wall(x0: 0, x1: 2, y0: 0, y1: 1)])
        XCTAssertEqual(low.filter(\.vertical).first?.worldVertices.map(\.y).max() ?? 0, 2.2, accuracy: 0.001)
        let high = RoomShell.clean([floor, try wall(x0: 0, x1: 2, y0: 0, y1: 6)])
        XCTAssertEqual(high.filter(\.vertical).first?.worldVertices.map(\.y).max() ?? 0, 3.2, accuracy: 0.001)
    }

    func testTheCeilingStandsInForAHiddenFloor() throws {
        var pose = matrix_identity_float4x4
        pose.columns.3 = SIMD4(0, 2.4, 0, 1)
        let ceiling = SurfacePatch(
            id: UUID(), pose: try Pose(pose),
            vertices: [Point3(.zero), Point3(SIMD3(2, 0, 0)), Point3(SIMD3(2, 0, 1)), Point3(SIMD3(0, 0, 1))],
            vertical: false, ceiling: true)
        XCTAssertTrue(ScanChecklist(surfaces: [ceiling], center: SIMD3(0, 1.5, 0)).floor, "2 m² of ceiling")
        XCTAssertEqual(ScanChecklist(surfaces: [ceiling], center: .zero).floorProgress, 0, "A ceiling isn't floor")
        // Cleaned: the wall runs from the estimated floor (2.5 m below) up to the measured ceiling.
        let cleaned = RoomShell.clean([ceiling, try wall(x0: 0, x1: 2, y0: 1, y1: 2.2)])
        let heights = try XCTUnwrap(cleaned.first(where: \.vertical)).worldVertices.map(\.y)
        XCTAssertEqual(heights.min() ?? 0, -0.1, accuracy: 0.001)
        XCTAssertEqual(heights.max() ?? 0, 2.4, accuracy: 0.001)
        XCTAssertFalse(cleaned.contains { !$0.vertical && $0.isCeiling && RoomShell.level(of: $0) < 2 })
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

    /// Touches land on scanned surfaces even where ARKit sees none right now: on the nearest, facing the viewer.
    func testTouchesLandOnTheNearestScannedSurface() throws {
        let floor = try horizontal(y: 0, w: 4, d: 4)
        let viewer = SIMD3<Float>(1, 1.5, 1)
        let down = SpatialRay(origin: viewer, direction: SIMD3(0, -1, 0))
        let table = try horizontal(y: 0.7, w: 4, d: 4)
        let hit = try XCTUnwrap(DrawingGeometry.nearestHit(down, surfaces: [floor, table]))
        XCTAssertEqual(hit.point.y, 0.7, accuracy: 0.001, "The table, not the floor below it")
        XCTAssertGreaterThan(hit.normal.y, 0.9)
        let up = SpatialRay(origin: viewer, direction: SIMD3(0, 1, 0))
        XCTAssertNil(DrawingGeometry.nearestHit(up, surfaces: [floor, table]), "Nothing up there")
        let beside = SpatialRay(origin: SIMD3(20, 1.5, 1), direction: SIMD3(0, -1, 0))
        XCTAssertNil(DrawingGeometry.nearestHit(beside, surfaces: [floor, table]), "Past the edge")
    }

    func testDetailLevelBars() {
        XCTAssertEqual(ScanProgress.detailLevel(featureCount: 5), 0)
        XCTAssertEqual(ScanProgress.detailLevel(featureCount: 20), 1)
        XCTAssertEqual(ScanProgress.detailLevel(featureCount: 130), 3)
        XCTAssertEqual(ScanProgress.detailLevel(featureCount: 900), 4)
    }
}

final class ScanChecklistTests: XCTestCase {
    private func patch(_ pose: simd_float4x4, w: Float, d: Float, vertical: Bool) throws -> SurfacePatch {
        SurfacePatch(
            id: UUID(), pose: try Pose(pose),
            vertices: [Point3(.zero), Point3(SIMD3(w, 0, 0)), Point3(SIMD3(w, 0, d)), Point3(SIMD3(0, 0, d))],
            vertical: vertical)
    }
    /// A wall `height` high from y = 0, starting at `origin` and running `width` along the plane-local x.
    private func wall(normal: SIMD3<Float>, at origin: SIMD3<Float>, width: Float, height: Float = 2) throws
        -> SurfacePatch
    {
        let along = SIMD3<Float>(-normal.z, 0, normal.x)
        let m = simd_float4x4(
            columns: (SIMD4(along, 0), SIMD4(normal, 0), SIMD4(simd_cross(along, normal), 0), SIMD4(origin, 1)))
        return try patch(m, w: width, d: height, vertical: true)
    }
    /// The four walls of a 4 × 4 m room around the origin, each facing inward.
    private func room() throws -> [SurfacePatch] {
        [
            try wall(normal: SIMD3(0, 0, -1), at: SIMD3(-2, 0, 2), width: 4),  // North, z = 2.
            try wall(normal: SIMD3(0, 0, 1), at: SIMD3(2, 0, -2), width: 4),  // South, z = -2.
            try wall(normal: SIMD3(-1, 0, 0), at: SIMD3(2, 0, 2), width: 4),  // East, x = 2.
            try wall(normal: SIMD3(1, 0, 0), at: SIMD3(-2, 0, -2), width: 4),  // West, x = -2.
        ]
    }

    func testFloorNeedsTwoSquareMetres() throws {
        let small = ScanChecklist(
            surfaces: [try patch(matrix_identity_float4x4, w: 1, d: 1, vertical: false)], center: .zero)
        XCTAssertFalse(small.floor)
        XCTAssertEqual(small.floorProgress, 0.5, accuracy: 0.001)
        XCTAssertTrue(
            ScanChecklist(
                surfaces: [try patch(matrix_identity_float4x4, w: 1.5, d: 1.5, vertical: false)], center: .zero
            )
            .floor)
    }

    func testWallsAllAroundCloseTheRoomWhateverTheirNumber() throws {
        let floor = try patch(matrix_identity_float4x4, w: 1.5, d: 1.5, vertical: false)
        let full = ScanChecklist(surfaces: [floor] + (try room()), center: SIMD3(0, 1.4, 0))
        XCTAssertEqual(full.wallCoverage, 1, accuracy: 0.001)
        XCTAssertTrue(full.complete)
        XCTAssertNil(full.target)
        // Three of four walls still close most of the view (a missing wall is like a wide opening).
        let three = ScanChecklist(surfaces: [floor] + Array(try room().prefix(3)), center: SIMD3(0, 1.4, 0))
        XCTAssertTrue(three.wallsComplete)
    }

    func testTheGuidePointsAtTheLargestGap() throws {
        // Only north and east: the gap is south-west, so the target lies there, 2 m out at eye height.
        let walls = [try room()[0], try room()[2]]
        let list = ScanChecklist(surfaces: walls, center: SIMD3(0, 1.4, 0))
        XCTAssertFalse(list.wallsComplete)
        let target = try XCTUnwrap(list.target)
        XCTAssertEqual(target.kind, .findWall)
        XCTAssertLessThan(target.point.x, 0)
        XCTAssertLessThan(target.point.z, 0)
        XCTAssertEqual(target.point.y, 1.4, accuracy: 0.001)
    }

    func testAWallSeenOnlyLowIsTheNextTarget() throws {
        // North and east done; the south wall seen only 60 cm high: sweep it up first.
        let low = try wall(normal: SIMD3(0, 0, 1), at: SIMD3(2, 0, -2), width: 4, height: 0.6)
        let list = ScanChecklist(surfaces: [try room()[0], try room()[2], low], center: .zero)
        let target = try XCTUnwrap(list.target)
        XCTAssertEqual(target.kind, .sweepUp)
        XCTAssertEqual(target.point.z, -2, accuracy: 0.01)
    }

    func testWallsEndingTogetherGiveTheCeilingAndFloor() throws {
        // North and east walls, both seen from 0 to 2 m: their shared top is the wall-ceiling edge.
        let walls = [try room()[0], try room()[2]]
        let list = ScanChecklist(surfaces: walls, center: SIMD3(0, 1.4, 0))
        XCTAssertTrue(list.ceilingFromWalls)
        XCTAssertTrue(list.floor, "The ceiling edge is the height reference")
        XCTAssertEqual(RoomShell.edgeHeight(walls, top: true) ?? 0, 2, accuracy: 0.001)
        // One wall alone isn't trusted.
        XCTAssertNil(RoomShell.edgeHeight([try room()[0]], top: true))
        // Cleaned: floor from the shared bottoms, a faint ceiling over the outline at 2 m.
        let cleaned = RoomShell.clean(walls)
        let ceiling = try XCTUnwrap(cleaned.first(where: \.isCeiling))
        XCTAssertEqual(RoomShell.level(of: ceiling), 2, accuracy: 0.001)
        XCTAssertTrue(cleaned.contains { !$0.vertical && !$0.isCeiling && abs(RoomShell.level(of: $0)) < 0.001 })
        let model = RoomGeometry(surfaces: cleaned, drawings: [])
        XCTAssertFalse(model.ceilings.isEmpty)
    }

    func testStagesAreCheckedButNeverBlockEachOther() {
        var progress = ScanProgress()
        XCTAssertEqual(ScanStage.allCases, [.level, .walls, .spots, .views, .connect])
        XCTAssertEqual(ScanStage.level.next, .walls)
        XCTAssertNil(ScanStage.connect.next)
        XCTAssertFalse(progress.isDone(.level))
        progress.checklist.ceilingProgress = 1
        XCTAssertTrue(progress.isDone(.level))
        progress.checklist.wallCoverage = 0.375
        XCTAssertEqual(progress.progress(of: .walls), 0.5, accuracy: 0.001)
        XCTAssertFalse(progress.isDone(.walls))
        // Saving needs only tracking, a map and a surface; the checks are advice.
        XCTAssertFalse(progress.canSave)
        progress.normalTracking = true
        progress.mapReady = true
        progress.surfaces = [
            SurfacePatch(
                id: UUID(), pose: .identity, vertices: [Point3(.zero), Point3(SIMD3(1, 0, 0)), Point3(SIMD3(1, 0, 1))],
                vertical: false)
        ]
        XCTAssertTrue(progress.canSave)
        XCTAssertFalse(progress.canFinish)
    }
}
