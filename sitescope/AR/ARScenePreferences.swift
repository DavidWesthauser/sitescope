import Foundation

/// What the camera view shows while scanning. Doesn't change what is saved in a room map.
enum ARScenePreferences {
    static let featurePointsKey = "scan.featurePoints"
    /// The yellow points ARKit tracks; where they are sparse, the scan is thin. On by default.
    static var featurePoints: Bool { UserDefaults.standard.object(forKey: featurePointsKey) as? Bool ?? true }
}
