import SwiftUI

/// The screen's name as an inline navigation title that is also the way to rename it: with a binding title and the
/// editor role, the title menu offers Rename, as in Files and Pages. The name is never shown twice on a screen.
/// The edit is saved shortly after typing stops and when the screen goes away; an empty name is never saved, the
/// stored one comes back instead. Without the right to rename (or offline, as projects and houses have no
/// revisions) the title is plain text.
private struct RenamableTitle: ViewModifier {
    let stored: String
    let canRename: Bool
    /// Saves a new name; calls the second argument when that fails, so the title shows the stored name again.
    let save: (String, @escaping @MainActor () -> Void) -> Void
    @State private var draft = ""
    /// The name last handed to `save`, so the pause and leaving the screen don't save the same name twice.
    @State private var sent: String?

    func body(content: Content) -> some View {
        Group {
            if canRename {
                content.navigationTitle($draft).toolbarRole(.editor)
            } else {
                content.navigationTitle(stored)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { draft = stored }
        .onChange(of: stored) { _, saved in
            draft = saved
            sent = nil
        }
        // The title field reports every keystroke and has no "done" event; a pause in typing counts as done.
        .task(id: draft) {
            guard canRename, draft != stored else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { commit() }
        }
        .onDisappear(perform: commit)
    }

    private func commit() {
        guard canRename else { return }
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            draft = stored
            return
        }
        guard trimmed != stored, trimmed != sent else { return }
        sent = trimmed
        save(trimmed) {
            sent = nil
            draft = stored
        }
    }
}

extension View {
    /// The record's name as the screen title, renamable from the title menu when `canRename` is true.
    func renamableTitle(
        _ stored: String, canRename: Bool, save: @escaping (String, @escaping @MainActor () -> Void) -> Void
    ) -> some View {
        modifier(RenamableTitle(stored: stored, canRename: canRename, save: save))
    }

    /// A short summary under the title ("1 house · 3 rooms"); iOS 26 and later, where the navigation bar has a
    /// subtitle.
    @ViewBuilder func titleSummary(_ text: String) -> some View {
        if #available(iOS 26, *) { navigationSubtitle(text) } else { self }
    }
}

/// "1 room", "3 rooms": counts in summaries and row subtitles.
func counted(_ count: Int, _ noun: String) -> String {
    count == 1 ? "1 \(noun)" : "\(count) \(noun)s"
}
