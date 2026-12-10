import XCTest
import simd

#if canImport(sitescopeCore)
    @testable import sitescopeCore
#else
    @testable import sitescope
#endif

final class RoomSearchTests: XCTestCase {
    private func look(_ search: inout RoomSearch, heading: Int, at time: TimeInterval) {
        let yaw = (Float(heading) + 0.5) * .pi / 2 - .pi
        for step in [0.0, 0.5, 0.8] {
            search.look(position: .zero, forward: SIMD3(sin(yaw), 0, cos(yaw)), at: time + step)
        }
    }

    /// The guide must never run out of advice: after a full turn without success it starts the next round.
    func testLookingAllAroundStartsTheNextRound() {
        var search = RoomSearch()
        search.detailLevel = 2
        for heading in 0..<3 { look(&search, heading: heading, at: Double(heading) * 2) }
        XCTAssertEqual(search.coverage.headings.count, 3)
        XCTAssertEqual(search.rounds, 0)
        XCTAssertNotNil(search.turn)
        look(&search, heading: 3, at: 6)
        XCTAssertEqual(search.rounds, 1)
        XCTAssertTrue(search.coverage.headings.isEmpty)
        XCTAssertNotNil(search.turn, "The arrow points somewhere again")
    }

    /// A blank wall can't be recognized, so staring at it doesn't count as having looked there.
    func testDirectionsWithoutDetailDoNotCount() {
        var search = RoomSearch()
        look(&search, heading: 0, at: 0)
        XCTAssertTrue(search.coverage.headings.isEmpty)
    }

    func testFindingTheRoomEndsTheTurningAndFillsTheBar() {
        var search = RoomSearch()
        search.found = true
        XCTAssertNil(search.turn)
        XCTAssertEqual(search.progress, 0.75)
        search.stableSeconds = 2
        XCTAssertEqual(search.progress, 1)
    }
}
