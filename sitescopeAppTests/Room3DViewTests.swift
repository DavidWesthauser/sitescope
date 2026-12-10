#if canImport(UIKit) && !canImport(sitescopeCore)
    import XCTest
    import UIKit
    import SwiftUI
    import RealityKit
    @testable import sitescope

    /// The 3D view of the fixture room builds and moves its camera in the simulator, without AR (T-009).
    @MainActor final class Room3DViewTests: XCTestCase {
        private var fixture: RoomGeometry {
            RoomGeometry(surfaces: Room3DFixture.room.surfaces ?? [], drawings: Room3DFixture.drawings)
        }

        func testFixtureRoomBuildsFloorWallsEdgesAndDrawings() throws {
            let model = fixture
            XCTAssertFalse(model.floors.isEmpty)
            XCTAssertFalse(model.walls.isEmpty)
            XCTAssertFalse(model.drawings.isEmpty)
            let scene = Room3DScene(model: model)
            scene.view.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
            let content = try XCTUnwrap(Array(scene.view.scene.anchors).last)
            XCTAssertEqual(content.children.count, 4, "Floors, walls, edges and drawings")
            XCTAssertTrue(content.children.allSatisfy { $0 is ModelEntity })
        }

        func testResetReturnsTheCameraToTheStartAfterRedraws() throws {
            let scene = Room3DScene(model: fixture)
            let camera = try XCTUnwrap(scene.view.scene.anchors.first?.children.first)
            let start = camera.position(relativeTo: nil)
            scene.update(RoomGeometry(surfaces: Room3DFixture.room.surfaces ?? [], drawings: []))
            scene.reset()
            XCTAssertEqual(simd_distance(camera.position(relativeTo: nil), start), 0, accuracy: 0.0001)
            XCTAssertEqual(Array(scene.view.scene.anchors).last?.children.count, 3, "No drawings left to draw")
        }
    }
#endif
