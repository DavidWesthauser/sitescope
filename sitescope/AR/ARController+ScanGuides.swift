import RealityKit
import UIKit
import simd

/// Markers in the room for what the scan still lacks: an orange beacon 1.5 m from where the scan started, at eye
/// height, in every direction not recorded yet. A beacon disappears once its direction is recorded.
extension ARController {
    func renderScanGuides() {
        guard mode == .mapping, let origin = scanOrigin else {
            removeScanGuides()
            return
        }
        let missing = Set(0..<4).subtracting(scan.coverage.headings)
        guard missing != scanGuideHeadings else { return }
        removeScanGuides()
        scanGuideHeadings = missing
        guard !missing.isEmpty else { return }
        let anchor = AnchorEntity(world: .zero)
        var material = UnlitMaterial(color: .systemOrange)
        material.blending = .transparent(opacity: .init(floatLiteral: 0.85))
        for heading in missing {
            // The middle of the 90-degree sector, as yaw = atan2(forward.x, forward.z) (see ScanCoverage).
            let yaw = (Float(heading) + 0.5) * .pi / 2 - .pi
            let direction = SIMD3<Float>(sin(yaw), 0, cos(yaw))
            let beacon = Entity()
            beacon.position = origin + direction * 1.5
            let sphere = ModelEntity(mesh: .generateSphere(radius: 0.07), materials: [material])
            let stem = ModelEntity(mesh: .generateBox(size: SIMD3(0.012, 0.35, 0.012)), materials: [material])
            stem.position = SIMD3(0, -0.25, 0)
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
        scanGuideHeadings = nil
    }
}
