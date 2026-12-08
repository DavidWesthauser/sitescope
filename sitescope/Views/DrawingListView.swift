import SwiftUI

/// The drawings of a room as a list, so they can be removed without opening AR. Members swipe to delete or use
/// Edit; deleting works offline and syncs with the room. View-only people see the list without delete.
struct DrawingListView: View {
    @Environment(AppViewModel.self) var appModel
    let roomID: UUID
    let editable: Bool

    private var drawings: [Annotation] { appModel.annotations.filter { $0.room_id == roomID } }

    var body: some View {
        List {
            Section {
                ForEach(Array(drawings.enumerated()), id: \.element.id) { index, drawing in
                    Label {
                        Text("\(Text(Self.name(of: drawing.kind))) \(index + 1)")
                    } icon: {
                        Image(systemName: Self.symbol(of: drawing.kind))
                    }
                    .accessibilityIdentifier("drawing.row")
                    .deleteDisabled(!editable)
                }
                .onDelete { delete($0) }
            }
        }
        .overlay {
            if drawings.isEmpty {
                ContentUnavailableView("No Drawings", systemImage: "scribble")
            }
        }
        .navigationTitle("Drawings")
        .toolbar { if editable && !drawings.isEmpty { EditButton() } }
    }

    private func delete(_ offsets: IndexSet) {
        let removed = offsets.map { drawings[$0] }
        appModel.run { for drawing in removed { try await appModel.deleteDrawing(drawing) } }
    }

    static func name(of kind: AnnotationKind) -> LocalizedStringKey {
        switch kind {
        case .line: "Line"
        case .area: "Shape"
        case .image: "Photo"
        case .arrow: "Arrow"
        case .marker: "Marker"
        case .text: "Text"
        }
    }
    static func symbol(of kind: AnnotationKind) -> String {
        switch kind {
        case .line: "scribble"
        case .area: "square.on.circle"
        case .image: "photo"
        case .arrow: "arrow.up.right"
        case .marker: "mappin"
        case .text: "textformat"
        }
    }
}
