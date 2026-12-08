import SwiftUI

/// A place's comments as a card, like under a YouTube video: "Comments" with their number and the newest comment;
/// tapping opens all of them in a sheet. Read again when the sheet closes, so new comments show.
struct CommentsSection: View {
    @Environment(AppViewModel.self) var appModel
    let scope: AccessScope
    @State private var comments: [Comment]?
    @State private var showing = false

    private var newest: Comment? {
        comments?.filter { $0.parent_id == nil }.max { $0.created_at < $1.created_at }
    }

    var body: some View {
        Section {
            Button {
                showing = true
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Text("Comments").font(.headline)
                        if let comments { Text(verbatim: "\(comments.count)").foregroundStyle(.secondary) }
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.secondary)
                    }
                    if !appModel.isOnline {
                        Text("Comments need a connection.").font(.subheadline).foregroundStyle(.secondary)
                    } else if let newest {
                        HStack(alignment: .top, spacing: 10) {
                            CommentAvatar(
                                name: newest.author?.display_name ?? appModel.name(of: newest.author_id), size: 26)
                            Text(verbatim: preview(of: newest)).font(.subheadline).lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    } else if comments != nil {
                        HStack(spacing: 10) {
                            CommentAvatar(name: appModel.myProfile?.display_name ?? "?", size: 26)
                            Text("Add a comment…").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("comments.open")
        }
        .task(id: appModel.isOnline) { await load() }
        .sheet(isPresented: $showing, onDismiss: reload) {
            NavigationStack {
                CommentsView(scope: scope)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { showing = false }.fontWeight(.semibold)
                        }
                    }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .environment(appModel)
        }
    }

    private func preview(of comment: Comment) -> String {
        if let body = comment.body { return body }
        return (comment.image_path != nil ? "Photo" : "Voice Message").localized
    }

    private func reload() { Task { await load() } }
    private func load() async {
        guard appModel.isOnline else {
            comments = nil
            return
        }
        comments = try? await appModel.comments(on: scope)
    }
}

/// A round avatar with the person's initial, in a colour that stays the same for a name.
struct CommentAvatar: View {
    let name: String
    let size: CGFloat
    var body: some View {
        let palette: [Color] = [.blue, .teal, .indigo, .orange, .pink, .green, .purple, .brown]
        let index = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % palette.count
        Text(verbatim: String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(palette[index].gradient, in: Circle())
            .accessibilityHidden(true)
    }
}
