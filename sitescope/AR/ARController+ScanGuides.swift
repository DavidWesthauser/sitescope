import RealityKit
import UIKit
import simd

/// Markers in the room for what the scan still lacks. While walls are missing, one orange marker sits where to look
/// next (a wall to sweep up, or the largest gap around the room); while directions are missing, one beacon 1.5 m
/// from the start in each of them. A marker disappears once its part is captured.
extension ARController {
    func renderScanGuides() {
        guard mode == .mapping, let origin = scanOrigin else {
            removeScanGuides()
            return
        }
        var points: [SIMD3<Float>] = []
        var key: [Int] = []
        if scan.nextStep == .walls, let target = scan.checklist.target {
            points = [target.point]
            // Moves only when the target moves by 25 cm or more.
            key = [-1] + [target.point.x, target.point.y, target.point.z].map { Int(($0 * 4).rounded()) }
        } else if scan.nextStep == .directions {
            let missing = Set(0..<4).subtracting(scan.coverage.headings).sorted()
            key = missing
            points = missing.map { heading in
                // The middle of the 90-degree sector, as yaw = atan2(forward.x, forward.z) (see ScanCoverage).
                let yaw = (Float(heading) + 0.5) * .pi / 2 - .pi
                return origin + SIMD3(sin(yaw), 0, cos(yaw)) * 1.5
            }
        }
        guard key != scanGuideKey else { return }
        removeScanGuides()
        scanGuideKey = key
        guard !points.isEmpty else { return }
        let anchor = AnchorEntity(world: .zero)
        var material = UnlitMaterial(color: .systemOrange)
        material.blending = .transparent(opacity: .init(floatLiteral: 0.85))
        for point in points {
            let beacon = Entity()
            beacon.position = point
            let sphere = ModelEntity(mesh: .generateSphere(radius: 0.08), materials: [material])
            let stem = ModelEntity(mesh: .generateBox(size: SIMD3(0.012, 0.4, 0.012)), materials: [material])
            stem.position = SIMD3(0, -0.28, 0)
            beacon.addChild(sphere)
            beacon.addChild(stem)
            anchor.addChild(beacon)
        }
        view.scene.addAnchor(anchor)
        scanGuides = anchor
    }

    func removeScanGuides() {
        if let scanGuides { view.scene.removeAnchor(scanGuides) }
        scanGuides = nil
        scanGuideKey = nil
    }
}
