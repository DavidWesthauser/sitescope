import ARKit

/// What the camera view shows while scanning. Both are on by default and can be switched off in Settings.
/// Neither changes what is saved in a room map.
enum ARScenePreferences {
    static let featurePointsKey = "scan.featurePoints"
    static let lidarMeshKey = "scan.lidarMesh"
    /// Fixed for the device: only phones with a LiDAR scanner build a mesh.
    static let meshSupported = ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)
    /// The yellow points ARKit tracks; where they are sparse, the scan is thin.
    static var featurePoints: Bool { UserDefaults.standard.object(forKey: featurePointsKey) as? Bool ?? true }
    /// The LiDAR mesh: shown while scanning, and freehand lines follow it instead of one flat plane.
    static var lidarMesh: Bool {
        meshSupported && (UserDefaults.standard.object(forKey: lidarMeshKey) as? Bool ?? true)
    }
}
