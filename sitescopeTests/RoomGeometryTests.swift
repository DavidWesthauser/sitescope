import XCTest
import simd

#if canImport(sitescopeCore)
    @testable import sitescopeCore
#else
    @testable import sitescope
#endif

final class RoomGeometryTests: XCTestCase {
    private let room = Room(project_id: UUID(), house_id: UUID(), name: "Kitchen")

    /// A floor patch of `width` × `depth` metres in the plane's x/z coordinates, at `origin`.
    private func floor(origin: SIMD3<Float> = .zero, width: Float = 4, depth: Float = 3) throws -> SurfacePatch {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = SIMD4(origin, 1)
        let w = width / 2
        let d = depth / 2
        return SurfacePatch(
            id: UUID(), pose: try Pose(matrix),
            vertices: [
                Point3(SIMD3(-w, 0, -d)), Point3(SIMD3(w, 0, -d)), Point3(SIMD3(w, 0, d)), Point3(SIMD3(-w, 0, d)),
            ],
            vertical: false)
    }
    /// A wall facing +z: the plane's y axis (its normal) turned to point along z.
    private func wall() throws -> SurfacePatch {
        var matrix = simd_float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(1, 0, 0)))
        matrix.columns.3 = SIMD4(0, 1.25, -1.5, 1)
        return SurfacePatch(
            id: UUID(), pose: try Pose(matrix),
            vertices: [Point3(SIMD3(-2, 0, -1.25)), Point3(SIMD3(2, 0, -1.25)), Point3(SIMD3(2, 0, 1.25))],
            vertical: true)
    }

    private func triangleArea(_ polygon: [SIMD2<Float>], _ indices: [UInt32]) -> Float {
        stride(from: 0, to: indices.count, by: 3).reduce(0) { sum, i in
            let a = polygon[Int(indices[i])]
            let b = polygon[Int(indices[i + 1])]
            let c = polygon[Int(indices[i + 2])]
            return sum + abs((b - a).x * (c - a).y - (b - a).y * (c - a).x) / 2
        }
    }

    func testConcavePolygonIsCoveredExactlyOnceInEitherWinding() {
        // An L shape: a 3 × 1 bar with a 1 × 1 block on its left end, area 4.
        let shape: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(3, 0), SIMD2(3, 1), SIMD2(1, 1), SIMD2(1, 2), SIMD2(0, 2)]
        for polygon in [shape, Array(shape.reversed())] {
            let indices = RoomGeometry.triangulate(polygon)
            XCTAssertEqual(indices.count, (polygon.count - 2) * 3)
            XCTAssertEqual(triangleArea(polygon, indices), 4, accuracy: 0.0001)
        }
    }

    func testDegeneratePolygonsGiveNoTriangles() {
        XCTAssertEqual(RoomGeometry.triangulate([SIMD2(0, 0), SIMD2(1, 0)]), [])
        XCTAssertEqual(RoomGeometry.triangulate([SIMD2(0, 0), SIMD2(1, 0), SIMD2(2, 0)]), [])
    }

    func testSurfacesAreFilledOnBothSidesAtTheirScannedPosition() throws {
        let patch = try floor(origin: SIMD3(1, 0, 2))
        let model = RoomGeometry(surfaces: [patch, try wall()], drawings: [])
        // Floor: two triangles, each twice (front and back).
        XCTAssertEqual(model.floors.indices.count, 12)
        XCTAssertEqual(model.floors.positions, patch.worldVertices)
        XCTAssertEqual(model.walls.indices.count, 6)
        XCTAssertFalse(model.edges.isEmpty)
        let bounds = try XCTUnwrap(model.bounds)
        XCTAssertEqual(bounds.lower.x, -2, accuracy: 0.0001, "The wall reaches x = -2")
        XCTAssertEqual(bounds.upper.x, 3, accuracy: 0.0001)
        XCTAssertEqual(bounds.upper.y, 2.5, accuracy: 0.0001)
    }

    func testDrawingRunsWhereARShowsIt() throws {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = SIMD4(0.5, 1, -1.5, 1)
        let line = Drawing(
            room: room, kind: .line, pose: try Pose(matrix),
            points: [Point3(SIMD3(0, 0, 0)), Point3(SIMD3(0.4, 0, 0)), Point3(SIMD3(0.4, 0.3, 0))])
        let path = try XCTUnwrap(RoomGeometry.paths(of: line).first)
        // Endpoints stay fixed when smoothing, moved by the drawing's pose.
        XCTAssertEqual(path.first, SIMD3(0.5, 1, -1.5))
        let end = try XCTUnwrap(path.last)
        XCTAssertEqual(simd_distance(end, SIMD3(0.9, 1.3, -1.5)), 0, accuracy: 0.0001)
        let model = RoomGeometry(surfaces: [], drawings: [line])
        XCTAssertFalse(model.drawings.isEmpty)
        XCTAssertEqual(model.bounds?.lower, SIMD3(0.5, 1, -1.5))
    }

    func testAreasCloseAndImagesKeepTheirPlaceAndSize() throws {
        let points = [Point3(SIMD3(0, 0, 0)), Point3(SIMD3(1, 0, 0)), Point3(SIMD3(1, 1, 0))]
        let area = Drawing(room: room, kind: .area, pose: .identity, points: points)
        XCTAssertEqual(RoomGeometry.paths(of: area).first?.count, 4)
        XCTAssertEqual(RoomGeometry.paths(of: area).first?.last, SIMD3(0, 0, 0))

        var photo = Drawing(room: room, kind: .image, pose: .identity, points: [Point3(.zero)])
        photo.image = SpatialImage(path: "a/b/c/photo-1.png", width: 0.4, height: 0.3)
        let model = RoomGeometry(surfaces: [], drawings: [photo])
        XCTAssertEqual(model.images.map(\.path), ["a/b/c/photo-1.png"])
        XCTAssertEqual(model.images.first?.width, 0.4)
        XCTAssertEqual(model.bounds?.upper.x ?? 0, 0.2, accuracy: 0.0001)
    }

    func testRoomWithoutScanOrDrawingsIsEmpty() {
        let model = RoomGeometry(surfaces: [], drawings: [])
        XCTAssertTrue(model.isEmpty)
        XCTAssertTrue(model.walls.isEmpty && model.floors.isEmpty && model.drawings.isEmpty)
    }

    func testCameraFramesTheRoomAndStaysWithinLimits() throws {
        let bounds = try XCTUnwrap(RoomGeometry(surfaces: [try floor()], drawings: []).bounds)
        var camera = OrbitCamera(framing: bounds)
        XCTAssertEqual(camera.target, bounds.center)
        XCTAssertGreaterThan(camera.position.y, bounds.center.y, "Starts looking down at the room")
        XCTAssertEqual(simd_distance(camera.position, camera.target), camera.distance, accuracy: 0.0001)

        camera.rotate(dx: 0, dy: 10)
        XCTAssertEqual(camera.pitch, OrbitCamera.pitchLimit, "Never flips over the top")
        camera.zoom(by: 1000)
        XCTAssertEqual(camera.distance, camera.minimumDistance)
        camera.zoom(by: 0.0001)
        XCTAssertEqual(camera.distance, camera.maximumDistance)
        camera.zoom(by: .nan)
        XCTAssertEqual(camera.distance, camera.maximumDistance)
    }

    func testPanMovesTheTargetInTheViewPlaneOnly() throws {
        let bounds = try XCTUnwrap(RoomGeometry(surfaces: [try floor()], drawings: []).bounds)
        var camera = OrbitCamera(framing: bounds)
        let forward = simd_normalize(camera.target - camera.position)
        let before = camera.target
        camera.pan(dx: 0.1, dy: 0.2)
        XCTAssertNotEqual(camera.target, before)
        XCTAssertEqual(simd_dot(camera.target - before, forward), 0, accuracy: 0.0001)
    }

    func testStrokeTubeMatchesTheSharedBuilder() throws {
        let controls = [Point3(SIMD3(0, 0, 0)), Point3(SIMD3(0.2, 0, 0)), Point3(SIMD3(0.2, 0.2, 0))]
        let tube = try XCTUnwrap(TubeMesh.stroke(controls, normal: SIMD3(0, 0, 1)))
        let smoothed = DrawingGeometry.smoothStroke(controls).count
        // Eight vertices per ring plus two end caps; eight quads per segment plus both caps.
        XCTAssertEqual(tube.positions.count, smoothed * 8 + 2)
        XCTAssertEqual(tube.indices.count, (smoothed - 1) * 8 * 6 + 8 * 6)
        XCTAssertNil(TubeMesh.path([SIMD3(0, 0, 0)], normal: SIMD3(0, 0, 1)))
        XCTAssertNil(TubeMesh.path([SIMD3(1, 1, 1), SIMD3(1, 1, 1)], normal: SIMD3(0, 0, 1)))
    }
}
