import SwiftUI

/// Settings: your name and account, sync, appearance, help and the app version; signing out last.
struct SettingsView: View {
    @Environment(AppViewModel.self) var appModel
    @AppStorage(AppearancePreference.storageKey) private var appearance = AppearancePreference.system
    @AppStorage(ARScenePreferences.featurePointsKey) private var featurePoints = true
    @AppStorage(ARScenePreferences.lidarMeshKey) private var lidarMesh = true
    @State private var name = ""
    @State private var signingOut = false
    @FocusState private var editingName: Bool

    var body: some View {
        Form {
            Section {
                LabeledContent("Name") {
                    TextField("Your name", text: $name)
                        .multilineTextAlignment(.trailing)
                        .textContentType(.name).submitLabel(.done)
                        .focused($editingName)
                        .onSubmit(saveName)
                        .disabled(!appModel.isOnline || appModel.myProfile == nil)
                        .accessibilityIdentifier("settings.displayName")
                }
                LabeledContent("Email", value: appModel.accountEmail ?? "–")
                if appModel.isAdmin {
                    NavigationLink {
                        AdministrationView()
                    } label: {
                        Label("Administration", systemImage: "person.badge.key")
                    }.accessibilityIdentifier("settings.admin")
                }
            } header: {
                Text("Account")
            } footer: {
                if !appModel.isOnline { Text("Your name can be changed when you’re online.") }
            }
            Section {
                if SyncStatusText.isVisible(appModel) {
                    LabeledContent("Status") { SyncStatusText() }
                }
                if appModel.pendingChanges > 0 {
                    LabeledContent("Waiting to Upload", value: "\(appModel.pendingChanges)")
                }
                Button("Sync Now", systemImage: "arrow.triangle.2.circlepath") { Task { await appModel.syncNow() } }
                    .disabled(!appModel.isOnline || appModel.isSyncing)
            } header: {
                Text("Sync")
            } footer: {
                Text(
                    (appModel.syncProblem ?? "Changes are saved on this iPhone first and upload when you’re online.")
                        .localized)
            }
            if !appModel.failedItems.isEmpty {
                Section {
                    ForEach(appModel.failedItems, id: \.key) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                            Text(item.reason).font(.footnote).foregroundStyle(.secondary)
                        }
                        .swipeActions {
                            Button("Retry", systemImage: "arrow.clockwise") { Task { await appModel.retry(item.key) } }
                                .tint(.accentColor)
                        }
                    }
                    Button("Retry All", systemImage: "arrow.clockwise") { Task { await appModel.retry() } }
                        .disabled(!appModel.isOnline || appModel.isSyncing)
                } header: {
                    Text("Couldn’t Upload")
                } footer: {
                    Text("These stay on this iPhone. Swipe one to retry it alone.")
                }
            }
            SyncNoticesSection()
            Section("General") {
                NavigationLink(value: Route.language) {
                    LabeledContent {
                        Text(verbatim: LanguageSettingsViewModel().current?.nativeName ?? "")
                    } label: {
                        Label("Language", systemImage: "globe")
                    }
                }
                .accessibilityIdentifier("settings.language")
                Picker(selection: $appearance) {
                    ForEach(AppearancePreference.allCases) { Text($0.label.localized).tag($0) }
                } label: {
                    Label("Appearance", systemImage: "circle.lefthalf.filled")
                }.accessibilityIdentifier("settings.appearance")
                NavigationLink {
                    TrackingTipsView()
                } label: {
                    Label("Scanning Tips", systemImage: "lightbulb")
                }
            }
            Section {
                Toggle(isOn: $featurePoints) {
                    Label("Feature Points", systemImage: "circle.dotted")
                }.accessibilityIdentifier("settings.featurePoints")
                if ARScenePreferences.meshSupported {
                    Toggle(isOn: $lidarMesh) {
                        Label("LiDAR Mesh", systemImage: "square.grid.3x3")
                    }.accessibilityIdentifier("settings.lidarMesh")
                }
            } header: {
                Text("Scanning")
            }
            Section {
                LabeledContent("Version", value: Self.version)
            } header: {
                Text("About")
            } footer: {
                Text(
                    "Spatial drawings for iOS 17 and later. Room recognition uses camera features from the saved scan; lighting and texture affect accuracy. Check drawings against the room before work."
                )
            }
            Section {
                Button("Sign Out", role: .destructive) { signingOut = true }
                    .accessibilityIdentifier("settings.signOut")
            }
        }
        .navigationTitle("Settings")
        .onAppear { name = appModel.myProfile?.display_name ?? "" }
        .onChange(of: editingName) { _, editing in
            if !editing { saveName() }
        }
        .alert("Sign Out?", isPresented: $signingOut) {
            Button("Sign Out", role: .destructive) { appModel.run { await appModel.signOut() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                appModel.waitingChanges == 0
                    ? "Your projects stay on this iPhone for the next sign-in."
                    : appModel.waitingChanges == 1
                        ? "1 change hasn’t uploaded yet. It stays on this iPhone and uploads after you sign in again."
                        : "\(appModel.waitingChanges) changes haven’t uploaded yet. They stay on this iPhone and upload after you sign in again."
            )
        }
    }

    private func saveName() {
        let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let current = appModel.myProfile?.display_name, text != current, !text.isEmpty else {
            name = appModel.myProfile?.display_name ?? name
            return
        }
        appModel.run { try await appModel.setDisplayName(text) }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        return
            "\(info?["CFBundleShortVersionString"] as? String ?? "–") (\(info?["CFBundleVersion"] as? String ?? "–"))"
    }
}
