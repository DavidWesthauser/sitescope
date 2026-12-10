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

    func testTinyDragsMakeNoShape() {
        XCTAssertNil(DrawingShape.rectangle.outline(from: .zero, to: SIMD2(0.01, 0.5)))
        XCTAssertNil(DrawingShape.circle.outline(from: .zero, to: SIMD2(0.005, 0)))
    }

    func testShapesAreValidAreas() throws {
        let room = Room(project_id: UUID(), house_id: UUID(), name: "Shapes")
        for shape in DrawingShape.allCases {
            let outline = try XCTUnwrap(shape.outline(from: .zero, to: SIMD2(0.4, 0.3)))
            let area = Drawing(
                room: room, kind: .area, pose: .identity, points: outline.map { Point3(SIMD3($0, 0)) })
            XCTAssertNoThrow(try area.validate(room: room), shape.rawValue)
        }
    }
}
