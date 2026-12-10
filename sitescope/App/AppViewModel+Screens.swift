/// The view models of screens that have their own, with the phone's storage they work on.
extension AppViewModel {
    func arViewModel(for room: Room, mode: ARMode) -> ARViewModel {
        ARViewModel(room: room, mode: mode, repository: local)
    }
    func room3DViewModel() -> Room3DViewModel { Room3DViewModel(repository: local) }
}
