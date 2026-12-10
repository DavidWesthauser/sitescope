import PhotosUI
import SwiftUI

/// Where a list row leads. Values, not views, so navigation state stays small and restorable.
enum Route: Hashable {
    case project(UUID)
    case house(UUID)
    case room(UUID)
    case settings
    case language
}

/// The prompt for creating a project, house or room: an alert with one text field. Names are then changed in edit
/// mode (`recordEditing`).
struct NamePrompt: ViewModifier {
    let title: String
    let placeholder: String
    @Binding var isPresented: Bool
    let save: (String) -> Void
    @State private var text = ""

    func body(content: Content) -> some View {
        content.alert(title.localized, isPresented: $isPresented) {
            TextField(placeholder.localized, text: $text).textInputAutocapitalization(.words)
            Button("Create") { save(text) }.disabled(DisplayName.normalized(text) == nil)
            Button("Cancel", role: .cancel) {}
        }
        .onChange(of: isPresented) { _, shown in
            if shown { text = "" }
        }
    }
}

extension View {
    func namePrompt(
        _ title: String, placeholder: String, isPresented: Binding<Bool>, save: @escaping (String) -> Void
    ) -> some View {
        modifier(NamePrompt(title: title, placeholder: placeholder, isPresented: isPresented, save: save))
    }
}

/// The destructive action of a screen, alone in its last section with a footer (CONVENTIONS.md). The confirmation
/// is attached to its button, names the item and offers Cancel. Only shown after tapping Edit, so nobody deletes by
/// accident while looking around.
struct DeleteSection: View {
    @Environment(\.editMode) private var editMode
    let title: String
    let name: String
    let message: String
    /// Only when deleting isn't possible right now (offline).
    let footer: String?
    let identifier: String
    var enabled = true
    let delete: () -> Void
    @State private var confirming = false

    var body: some View {
        if editMode?.wrappedValue == .active {
            Section {
                Button(title.localized, role: .destructive) { confirming = true }
                    .disabled(!enabled)
                    .accessibilityIdentifier(identifier)
                    .confirmationDialog("Delete “\(name)”?", isPresented: $confirming, titleVisibility: .visible) {
                        Button(title.localized, role: .destructive, action: delete)
                            .accessibilityIdentifier("\(identifier).confirm")
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(message.localized + " " + "This can’t be undone.".localized)
                    }
            } footer: {
                if let footer { Text(footer.localized) }
            }
        }
    }
}

/// The description of a project, house or room (a database column), edited in place like Notes: saved when editing
/// ends or the screen goes away, and only if it changed. Read-only without the right or, where `needsConnection`,
/// offline.
struct DescriptionSection: View {
    let stored: String?
    let placeholder: String
    let editable: Bool
    var footer: String?
    let identifier: String
    let save: (String) -> Void
    @State private var draft = ""
    @FocusState private var editing: Bool

    // The modifiers sit on the field, not on the Section: a List applies a section's modifiers to each of its
    // parts (header, rows), which showed two Done buttons and saved twice.
    var body: some View {
        Section {
            if editable {
                TextField(placeholder.localized, text: $draft, axis: .vertical)
                    .lineLimit(3...12)
                    .focused($editing)
                    .accessibilityIdentifier(identifier)
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            if editing {
                                Spacer()
                                Button("Done") { editing = false }
                            }
                        }
                    }
                    .onAppear { draft = stored ?? "" }
                    .onChange(of: stored) { _, saved in if !editing { draft = saved ?? "" } }
                    .onChange(of: editing) { _, now in if !now { commit() } }
                    .onDisappear { commit() }
            } else {
                Text(stored ?? "No description").foregroundStyle(stored == nil ? .secondary : .primary)
            }
        } header: {
            Text("Description")
        } footer: {
            if let footer { Text(footer.localized) }
        }
    }

    private func commit() {
        guard draft.trimmingCharacters(in: .whitespacesAndNewlines) != (stored ?? "") else { return }
        save(draft)
    }
}

/// A list row: icon, title and a secondary line, with the record's sync state at the trailing edge.
struct RecordRow: View {
    @Environment(AppViewModel.self) var appModel
    let title: String
    let subtitle: String
    let systemImage: String
    let state: ItemSyncState
    /// The place whose image replaces the symbol once it is loaded; nil keeps the symbol.
    var scope: AccessScope?
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var thumbnailSize: CGFloat = 40
    /// Small and decoded once: the stored image is up to 1600 px, far too large to decode for every row redrawn.
    @State private var thumbnail: UIImage?

    var body: some View {
        // At accessibility sizes the badge goes under the text, so long names keep the full row width.
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
        layout {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(subtitle.localized).font(.subheadline).foregroundStyle(.secondary)
                }
            } icon: {
                if let thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                        .frame(width: thumbnailSize, height: thumbnailSize)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: systemImage).foregroundStyle(.tint).accessibilityHidden(true)
                }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            SyncBadge(state: state)
        }
        .accessibilityElement(children: .combine)
        .task(id: appModel.imageVersion) {
            guard let scope else { return }
            await appModel.loadImage(of: scope)
            let data = appModel.image(of: scope)
            thumbnail = await data.flatMap(UIImage.init(data:))?.byPreparingThumbnail(
                ofSize: CGSize(width: 160, height: 160))
        }
    }
}
