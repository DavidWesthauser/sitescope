import RealityKit
import SwiftUI
import UIKit

/// A scanned room as a 3D model, anywhere and offline, without the camera (T-009). Shows the saved surfaces and the
/// drawings where AR places them (`RoomModel`). One finger turns, two fingers move, pinching zooms, a double tap
/// or Reset View goes back to the start. Pinned photos are loaded first, so the model appears complete at once.
/// By default walls and floor are cleaned up (`RoomShell`); the menu also shows the surfaces as scanned, and the
/// export takes what is shown.
struct RoomModelView: View {
    @EnvironmentObject var store: Store
    let room: Room
    /// Set by previews, which have no signed-in store.
    var drawings: [Annotation]?
    @StateObject private var viewModel = RoomModelViewModel()
    /// Shows the surfaces exactly as scanned instead of the cleaned-up room (`RoomShell`).
    @State private var asScanned = false

    /// Where photos come from. Previews have no signed-in store and show the model without photos.
    private var repository: DataRepository? { drawings == nil ? try? store.requireRepository() : nil }

    var body: some View {
        let surfaces = room.surfaces ?? []
        let model = RoomModel(
            surfaces: asScanned ? surfaces : RoomShell.clean(surfaces),
            drawings: drawings ?? store.annotations.filter { $0.room_id == room.id })
        Group {
            if model.isEmpty {
                ContentUnavailableView(
                    "No Scan Yet", systemImage: "cube.transparent",
                    description: Text("Scan “\(room.name)” on an iPhone to see it in 3D."))
            } else if let textures = viewModel.textures ?? (model.images.isEmpty ? [:] : nil) {
                RoomModelContainer(model: model, textures: textures, viewModel: viewModel)
                    .ignoresSafeArea(edges: .bottom)
                    .accessibilityElement()
                    .accessibilityLabel("3D model of “\(room.name)”")
                    .accessibilityHint("Drag to turn, pinch to zoom, two fingers to move.")
                    .safeAreaInset(edge: .bottom) {
                        Text("Drag to turn · Pinch to zoom · Two fingers to move")
                            .font(.footnote).foregroundStyle(.secondary)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(.regularMaterial, in: Capsule())
                            .padding(.bottom, 8)
                            .accessibilityHidden(true)
                    }
            } else {
                ProgressView("Loading photos…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemGroupedBackground))
            }
        }
        .task(id: model.images.map(\.path)) { await viewModel.loadTextures(for: model, from: repository) }
        .navigationTitle(room.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !model.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Reset View", systemImage: "arrow.counterclockwise") { viewModel.resetView() }
                        .accessibilityIdentifier("model.reset")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Model", selection: $asScanned) {
                            Label("Cleaned Up", systemImage: "cube").tag(false)
                            Label("As Scanned", systemImage: "square.3.layers.3d").tag(true)
                        }
                    } label: {
                        Label("Model", systemImage: asScanned ? "square.3.layers.3d" : "cube")
                    }
                    .accessibilityIdentifier("model.mode")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("3D Model with Photos (USDZ)", systemImage: "cube") { export(model, as: .usdz) }
                        Button("Mesh Only (OBJ)", systemImage: "square.grid.3x3") { export(model, as: .obj) }
                    } label: {
                        if viewModel.exporting {
                            ProgressView()
                        } else {
                            Label("Export", systemImage: "square.and.arrow.up")
                        }
                    }
                    .disabled(viewModel.exporting)
                    .accessibilityIdentifier("model.export")
                }
            }
        }
        .sheet(item: $viewModel.shared) { ShareSheet(items: $0.urls) }
    }

    private func export(_ model: RoomModel, as format: RoomModelViewModel.ExportFormat) {
        Task {
            do {
                try await viewModel.export(model, named: room.name, as: format, from: repository)
            } catch {
                store.report(error)
            }
        }
    }
}

/// The system share sheet (AirDrop, Files, Mail, Quick Look of USDZ).
private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Hosts the view model's scene. The scene is kept by the view model, so the reset button reaches it without
/// setting state while SwiftUI builds the view.
private struct RoomModelContainer: UIViewRepresentable {
    let model: RoomModel
    let textures: [String: TextureResource]
    let viewModel: RoomModelViewModel

    func makeUIView(context: Context) -> ARView {
        viewModel.scene(for: model, textures: textures).view
    }
    func updateUIView(_ view: ARView, context: Context) {
        _ = viewModel.scene(for: model, textures: textures)
    }
}

#if DEBUG
    /// A 4 × 3 m room with floor, three walls, a line and a marked area, for previews and layout checks.
    enum RoomModelFixture {
        static let room: Room = {
            var room = Room(project_id: UUID(), house_id: UUID(), name: "Sample Room")
            room.surfaces = [
                patch(at: SIMD3(0, 0, 0), turn: nil, width: 4, depth: 3, vertical: false),
                patch(at: SIMD3(0, 1.25, -1.5), turn: (.pi / 2, SIMD3(1, 0, 0)), width: 4, depth: 2.5, vertical: true),
                patch(at: SIMD3(-2, 1.25, 0), turn: (.pi / 2, SIMD3(0, 0, 1)), width: 2.5, depth: 3, vertical: true),
                patch(at: SIMD3(2, 1.25, 0), turn: (.pi / 2, SIMD3(0, 0, 1)), width: 2.5, depth: 3, vertical: true),
            ]
            return room
        }()
        static let drawings: [Annotation] = {
            var wall = matrix_identity_float4x4
            wall.columns.3 = SIMD4(-0.5, 1, -1.49, 1)
            // A translation matrix is a valid pose, so `try!` cannot fail here.
            let line = Annotation(
                room: room, kind: .line, pose: try! Pose(wall),
                points: [Point3(SIMD3(0, 0, 0)), Point3(SIMD3(0.4, 0.3, 0)), Point3(SIMD3(0.9, 0, 0))])
            var floor = simd_float4x4(simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0)))
            floor.columns.3 = SIMD4(0.8, 0.01, 0.5, 1)
            // A rotation and translation is a valid pose, so `try!` cannot fail here.
            let area = Annotation(
                room: room, kind: .area, pose: try! Pose(floor),
                points: [
                    Point3(SIMD3(0, 0, 0)), Point3(SIMD3(0.8, 0, 0)), Point3(SIMD3(0.8, 0.6, 0)),
                    Point3(SIMD3(0, 0.6, 0)),
                ])
            return [line, area]
        }()
        private static func patch(
            at origin: SIMD3<Float>, turn: (Float, SIMD3<Float>)?, width: Float, depth: Float, vertical: Bool
        ) -> SurfacePatch {
            var matrix = turn.map { simd_float4x4(simd_quatf(angle: $0.0, axis: $0.1)) } ?? matrix_identity_float4x4
            matrix.columns.3 = SIMD4(origin, 1)
            let w = width / 2
            let d = depth / 2
            // A rotation and translation is a valid pose, so `try!` cannot fail here.
            return SurfacePatch(
                id: UUID(), pose: try! Pose(matrix),
                vertices: [
                    Point3(SIMD3(-w, 0, -d)), Point3(SIMD3(w, 0, -d)), Point3(SIMD3(w, 0, d)), Point3(SIMD3(-w, 0, d)),
                ],
                vertical: vertical)
        }
    }

    #Preview {
        NavigationStack {
            RoomModelView(room: RoomModelFixture.room, drawings: RoomModelFixture.drawings)
        }
        .environmentObject(Store())
    }
#endif
