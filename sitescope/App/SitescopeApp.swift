import SwiftUI
import UIKit

@main struct SitescopeApp: App {
    @State private var appModel = Self.makeAppModel()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppearancePreference.storageKey) private var appearance = AppearancePreference.system
    /// The language chosen in the app; empty follows the iPhone.
    @AppStorage(LanguageOverride.storageKey) private var language = ""
    init() {
        // HIG (Text fields): show a Clear button at the trailing end of single-line text fields.
        UITextField.appearance().clearButtonMode = .whileEditing
        #if DEBUG
            /// UI tests pass this flag so transitions do not delay element queries; Release builds are unaffected.
            if ProcessInfo.processInfo.arguments.contains("-disableAnimations") {
                UIView.setAnimationsEnabled(false)
            }
        #endif
    }
    private static func makeAppModel() -> AppViewModel {
        #if DEBUG
            /// UI tests run against a server in memory instead of Supabase.
            if let model = FakeSupabase.viewModel(arguments: ProcessInfo.processInfo.arguments) { return model }
        #endif
        return AppViewModel()
    }
    var body: some Scene {
        WindowGroup {
            // The app is only usable while signed in; signed in, it works offline.
            Group {
                if appModel.signedIn {
                    ProjectListView()
                } else {
                    SignInView()
                }
            }
            .environment(appModel)
            // A chosen language applies at once: SwiftUI texts read the locale, plain strings `LanguageOverride`.
            // A new identity redraws every screen, so no text stays in the old language; the project list then
            // reopens Settings > Language (`LanguageOverride.takeReopenRequest`).
            .environment(\.locale, language.isEmpty ? .autoupdatingCurrent : Locale(identifier: language))
            .id(language)
            .appAppearance(appearance)
            .alert(
                "Couldn’t Complete the Action",
                isPresented: Binding(get: { appModel.error != nil }, set: { if !$0 { appModel.dismissError() } })
            ) {
                Button("OK") { appModel.dismissError() }
            } message: {
                Text((appModel.error ?? "").localized)
            }
            // Links from the confirmation and password emails come back here (`AuthLink.redirect`).
            .onOpenURL { url in Task { await appModel.handleAuthLink(url) } }
            .sheet(
                isPresented: Binding(
                    get: { appModel.choosingNewPassword }, set: { if !$0 { appModel.cancelNewPassword() } })
            ) {
                NewPasswordView().environment(appModel)
            }
            .alert(
                "Done",
                isPresented: Binding(
                    get: { appModel.authNotice != nil }, set: { if !$0 { appModel.dismissAuthNotice() } })
            ) {
                Button("OK") { appModel.dismissAuthNotice() }
            } message: {
                Text((appModel.authNotice ?? "").localized)
            }
            // Coming back to the app uploads what waited and fetches what others changed (T-008).
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { appModel.syncSoon() }
            }
        }
    }
}
