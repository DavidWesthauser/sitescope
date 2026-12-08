import SwiftUI

/// Edit mode for a project, house or room, as in Contacts: an Edit button in the navigation bar switches the screen
/// into editing, where the name becomes a text field at the top (`NameEditSection`) and the image gets an Edit menu
/// (`ImageHeader`). Done saves the name; an empty or unchanged name is never saved, the stored one comes back.
/// Outside edit mode the name is the plain inline title. The screen owns `draft` and `editMode` and hands them in.
private struct RecordEditing: ViewModifier {
    let stored: String
    /// Whether the Edit button shows at all (the caller may change the name or the image).
    let canEdit: Bool
    /// Whether Edit can be tapped right now (for example, projects and houses need a connection).
    let editEnabled: Bool
    /// Whether the name may be saved (renaming always needs a connection).
    let canRename: Bool
    @Binding var draft: String
    @Binding var editMode: EditMode
    let save: (String) -> Void

    func body(content: Content) -> some View {
        content
            // The navigation bar already separates the content; the list's own top inset left a large gap.
            .contentMargins(.top, 0, for: .scrollContent)
            .navigationTitle(stored)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if canEdit {
                    ToolbarItem(placement: .topBarTrailing) {
                        EditButton()
                            .disabled(!editEnabled && editMode != .active)
                            .accessibilityIdentifier("record.edit")
                    }
                }
            }
            .onAppear { draft = stored }
            .onChange(of: editMode) { old, new in
                if new == .active && old != .active {
                    draft = stored
                } else if old == .active && new != .active {
                    commit()
                }
            }
            .onChange(of: stored) { _, saved in if editMode != .active { draft = saved } }
            // Losing the right (or the connection for projects and houses) ends editing and saves what is typed.
            .onChange(of: editEnabled) { _, enabled in if !enabled && editMode == .active { editMode = .inactive } }
            .onDisappear { if editMode == .active { commit() } }
            // Outermost, so the Edit button in the toolbar and the list read the same edit mode.
            .environment(\.editMode, $editMode)
    }

    private func commit() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { if trimmed.isEmpty { draft = stored } }
        guard canRename, !trimmed.isEmpty, trimmed != stored else { return }
        save(trimmed)
    }
}

/// The name as a text field at the top of the screen, only in edit mode.
struct NameEditSection: View {
    @Environment(\.editMode) private var editMode
    let placeholder: String
    @Binding var draft: String
    /// False offline: the field stays visible but read-only, and the footer says why.
    let editable: Bool
    let identifier: String

    var body: some View {
        if editMode?.wrappedValue == .active {
            Section {
                TextField(placeholder.localized, text: $draft)
                    .font(.title3.weight(.semibold))
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .onSubmit { editMode?.wrappedValue = .inactive }
                    .disabled(!editable)
                    .accessibilityIdentifier(identifier)
            } footer: {
                if !editable {
                    Text("Renaming needs a connection.")
                } else if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("A name is required; the current one stays.").foregroundStyle(Color("Warning"))
                }
            }
        }
    }
}

extension View {
    /// Contacts-style edit mode with the record's name as the inline title; see `RecordEditing`.
    func recordEditing(
        _ stored: String, canEdit: Bool, editEnabled: Bool, canRename: Bool, draft: Binding<String>,
        editMode: Binding<EditMode>, save: @escaping (String) -> Void
    ) -> some View {
        modifier(
            RecordEditing(
                stored: stored, canEdit: canEdit, editEnabled: editEnabled, canRename: canRename, draft: draft,
                editMode: editMode, save: save))
    }

    /// A short summary under the title ("1 house · 3 rooms"); iOS 26 and later, where the navigation bar has a
    /// subtitle.
    @ViewBuilder func titleSummary(_ text: String) -> some View {
        if #available(iOS 26, *) { navigationSubtitle(text) } else { self }
    }
}

/// "1 room", "3 rooms": counts in summaries and row subtitles.
func counted(_ count: Int, _ noun: String) -> String {
    // The catalog has "1 room" and "%lld rooms" for every noun used, so other languages can inflect it.
    count == 1 ? "1 \(noun)".localized : String(format: "%lld \(noun)s".localized, count)
}
