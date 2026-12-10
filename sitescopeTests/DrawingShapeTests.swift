import XCTest
import simd

#if canImport(sitescopeCore)
    @testable import sitescopeCore
#else
    @testable import sitescope
#endif

final class DrawingShapeTests: XCTestCase {
    func testRectangleAndTriangleStayLevelWhicheverWayTheDragGoes() throws {
        // Dragged from bottom right to top left: the edges still run along the plane's axes.
        let rectangle = try XCTUnwrap(DrawingShape.rectangle.outline(from: SIMD2(1, 0), to: SIMD2(0, 0.5)))
        XCTAssertEqual(rectangle, [SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 0.5), SIMD2(0, 0.5)])
        let triangle = try XCTUnwrap(DrawingShape.triangle.outline(from: SIMD2(0, 0), to: SIMD2(1, 1)))
        XCTAssertEqual(triangle, [SIMD2(0, 0), SIMD2(1, 0), SIMD2(0.5, 1)], "Flat side down, point up")
    }

    func testCircleIsCentredOnTheStart() throws {
        let circle = try XCTUnwrap(DrawingShape.circle.outline(from: SIMD2(1, 1), to: SIMD2(1.5, 1)))
        XCTAssertEqual(circle.count, 48)
        for point in circle { XCTAssertEqual(simd_distance(point, SIMD2(1, 1)), 0.5, accuracy: 0.0001) }
    }

    func testTinyDragsMakeNoShapeAndTapsMakeASmallOne() {
        XCTAssertNil(DrawingShape.rectangle.outline(from: .zero, to: SIMD2(0.01, 0.5)))
        XCTAssertNil(DrawingShape.circle.outline(from: .zero, to: SIMD2(0.005, 0)))
        let tapped = DrawingShape.rectangle.outline(around: SIMD2(2, 2))
        XCTAssertEqual(tapped.first, SIMD2(1.85, 1.85))
        XCTAssertEqual(tapped[2], SIMD2(2.15, 2.15))
        XCTAssertEqual(DrawingShape.circle.outline(around: .zero).count, 48)
    }

    func testShapesAreValidAreas() throws {
        let room = Room(project_id: UUID(), house_id: UUID(), name: "Shapes")
        for shape in DrawingShape.allCases {
            let outline = try XCTUnwrap(shape.outline(from: .zero, to: SIMD2(0.4, 0.3)))
            let area = Annotation(
                room: room, kind: .area, pose: .identity, points: outline.map { Point3(SIMD3($0, 0)) })
            XCTAssertNoThrow(try area.validate(room: room), shape.rawValue)
        }
    }
}
