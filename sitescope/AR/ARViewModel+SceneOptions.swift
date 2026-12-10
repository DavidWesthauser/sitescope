import RealityKit

/// What the camera view shows besides the app's own drawings.
extension ARViewModel {
    /// Feature points while scanning and while searching for the room: recognition matches the same points.
    func applySceneOptions() {
        var options: ARView.DebugOptions = []
        if ARScenePreferences.featurePoints && (mode == .mapping || localization.state != .aligned) {
            options.insert(.showFeaturePoints)
        }
        #if DEBUG
            options.formUnion(ARDebugSettings.shared.debugOptions)
        #endif
        view.debugOptions = options
    }
}
