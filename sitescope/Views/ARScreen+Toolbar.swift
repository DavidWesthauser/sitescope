import PhotosUI
import RealityKit
import SwiftUI

/// The controls while drawing and looking: a bar at the top, tools or the touched drawing at the bottom. Drawings
/// save themselves, so there is nothing to confirm.
extension ARScreen {
    /// Done, undo and a menu with what is rarely needed.
    var drawingBar: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Text("Done").fontWeight(.semibold).coachBarCapsule()
            }
            .accessibilityHint("Closes AR and goes back to the room.")
            .accessibilityIdentifier("ar.done")
            Spacer()
            if ar.canUndo {
                Button {
                    ar.undo()
                } label: {
                    barSymbol("arrow.uturn.backward")
                }
                .accessibilityLabel("Undo")
                .accessibilityIdentifier("drawing.undo")
            }
            Menu {
                moreMenu
            } label: {
                barSymbol("ellipsis")
            }
            .accessibilityLabel("More")
            .accessibilityIdentifier("drawing.more")
        }
        .font(.body).buttonStyle(.plain).foregroundStyle(.white)
    }
    private func barSymbol(_ name: String) -> some View {
        Image(systemName: name).font(.body.weight(.semibold)).frame(width: 44, height: 44)
            .background(.ultraThinMaterial, in: Circle())
    }

    @ViewBuilder var moreMenu: some View {
        if mode == .editing {
            Button(scanMore ? "Stop Scanning" : "Scan More Surfaces", systemImage: "viewfinder") {
                ar.resumeCamera()
                scanMore.toggle()
                ar.showSurfaceGuides = scanMore
            }
            Button("Choose Photo from Files", systemImage: "folder") {
                ar.tool = .image
                importing = true
            }
        } else {
            Toggle("Show Surface Outlines", systemImage: "square.dashed", isOn: $ar.showSurfaceGuides)
        }
        Button("Restart Recognition", systemImage: "arrow.clockwise") { ar.startMap() }.disabled(!ar.ready)
    }

    @ViewBuilder var bottomControls: some View {
        if let item = ar.selected {
            if manager { selectionCard(item) }
        } else if mode == .walkthrough {
            if manager {
                Button {
                    ar.startDrawing()
                } label: {
                    Label("Draw", systemImage: "pencil.tip.crop.circle").coachCapsule(prominent: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("drawing.start")
            }
        } else if scanMore {
            VStack(spacing: 10) {
                Text("Move around missed walls and corners.").font(.subheadline)
                Button {
                    scanMore = false
                    ar.showSurfaceGuides = false
                } label: {
                    Text("Done Scanning").coachCapsule(prominent: true)
                }.buttonStyle(.plain)
            }.padding(16).frame(maxWidth: .infinity).background(panel)
        } else {
            VStack(spacing: 10) {
                if let hintText { hint(hintText) }
                if ar.replacing != nil {
                    Button {
                        ar.cancelReposition()
                    } label: {
                        Text("Cancel Moving").coachCapsule()
                    }.buttonStyle(.plain)
                }
                VStack(spacing: 0) {
                    if choosingColor {
                        DrawingColorRow(selected: ar.color) {
                            ar.color = $0
                            choosingColor = false
                        }
                        .padding(.horizontal, 8)
                    }
                    if ar.tool == .area { shapePicker }
                    drawingToolbar
                }
                .background(panel)
            }
            .animation(.easeInOut(duration: 0.2), value: choosingColor)
            .animation(.easeInOut(duration: 0.2), value: ar.tool)
        }
    }
    private var panel: some View {
        RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.ultraThinMaterial)
    }

    /// What to do, only while it isn't obvious: a short note, or before the first drawing.
    var hintText: String? {
        if let hint = ar.hint { return hint }
        if ar.imageLoading { return "Loading photo…" }
        if ar.tool == .image { return ar.draftImage == nil ? "Choose a photo" : "Tap a surface to place the photo" }
        if ar.canUndo || !ar.draft.isEmpty { return nil }
        return ar.tool == .area ? "Drag on a surface to draw the shape" : "Drag on a surface to draw"
    }
    func hint(_ text: String) -> some View {
        Text(text.localized).font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .allowsHitTesting(false)
    }

    /// Line, shape, photo, then the colour and holding the view, as in Markup.
    var drawingToolbar: some View {
        HStack(spacing: 0) {
            toolButton(.line, title: "Draw", symbol: "scribble")
            toolButton(.area, title: "Shape", symbol: "square.on.circle")
            toolButton(.image, title: "Photo", symbol: "photo")
            Button {
                choosingColor.toggle()
            } label: {
                DrawingColorDot(color: ar.color, size: 26, ringed: choosingColor)
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Color")
            .accessibilityValue(Text(ar.color.name))
            .accessibilityIdentifier("drawing.color")
            Button {
                ar.freezeView()
            } label: {
                Image(systemName: ar.frozenFrame == nil ? "pause.circle" : "play.circle.fill")
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .disabled(ar.lockingView || (ar.frozenFrame == nil && !ar.targetReady))
            .accessibilityLabel(ar.frozenFrame == nil ? "Freeze View" : "Live Camera")
            .accessibilityHint("A frozen view lets you draw without holding the iPhone still.")
            .accessibilityIdentifier("drawing.lock")
        }
        .font(.title3).buttonStyle(.plain).foregroundStyle(.white)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawing.tools")
    }

    func toolButton(_ kind: DrawingKind, title: LocalizedStringKey, symbol: String) -> some View {
        let selected = ar.tool == kind
        return Button {
            selectTool(kind)
        } label: {
            Image(systemName: symbol)
                .symbolVariant(selected ? .fill : .none)
                .frame(width: 44, height: 44)
                .background(selected ? AnyShapeStyle(.white.opacity(0.22)) : AnyShapeStyle(.clear), in: Circle())
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(kind == .image ? "drawing.image" : "drawing.tool.\(kind.rawValue)")
    }
    func selectTool(_ kind: DrawingKind) {
        choosingColor = false
        if kind != .image && ar.tool == .image { ar.cancelImageRequest() }
        ar.clearDraft()
        ar.tool = kind
        if kind == .image { pickingPhoto = true }
    }

    /// Rectangle, circle or triangle.
    var shapePicker: some View {
        HStack(spacing: 4) {
            ForEach(DrawingShape.allCases) { shape in
                let selected = ar.shape == shape
                Button {
                    ar.shape = shape
                } label: {
                    Image(systemName: Self.symbol(of: shape)).symbolVariant(selected ? .fill : .none)
                        .font(.title3).frame(width: 56, height: 44)
                        .background(
                            selected ? AnyShapeStyle(.white.opacity(0.22)) : AnyShapeStyle(.clear), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Self.name(of: shape))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("drawing.shape.\(shape.rawValue)")
            }
        }
        .padding(.top, 6)
    }
    private static func symbol(of shape: DrawingShape) -> String {
        switch shape {
        case .rectangle: "rectangle"
        case .circle: "circle"
        case .triangle: "triangle"
        }
    }
    private static func name(of shape: DrawingShape) -> LocalizedStringKey {
        switch shape {
        case .rectangle: "Rectangle"
        case .circle: "Circle"
        case .triangle: "Triangle"
        }
    }

    // MARK: A touched drawing

    /// What can be done with the drawing that was tapped: its colour or size, moving and deleting it.
    func selectionCard(_ item: Drawing) -> some View {
        VStack(spacing: 12) {
            HStack {
                Text(DrawingListView.name(of: item.kind)).font(.headline)
                Spacer()
                Button {
                    ar.selected = nil
                } label: {
                    Image(systemName: "xmark").font(.footnote.weight(.bold)).frame(width: 32, height: 32)
                        .background(.white.opacity(0.15), in: Circle()).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Close")
            }
            if item.kind == .image {
                photoControls(item)
            } else {
                DrawingColorRow(selected: item.tint) { color in ar.change(item) { $0.tint = color } }
            }
            HStack(spacing: 10) {
                Button {
                    ar.reposition(item)
                } label: {
                    Label("Move", systemImage: "arrow.up.and.down.and.arrow.left.and.right").coachCapsule()
                }
                .accessibilityIdentifier("drawing.move")
                Spacer()
                Button {
                    ar.deleteDrawing(item)
                } label: {
                    Label("Delete", systemImage: "trash").coachCapsule().foregroundStyle(.red)
                }
                .accessibilityIdentifier("drawing.delete")
            }
        }
        .buttonStyle(.plain).foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(panel)
    }
    @ViewBuilder private func photoControls(_ item: Drawing) -> some View {
        if let image = item.image {
            HStack(spacing: 12) {
                Text("\(image.width, format: .number.precision(.fractionLength(2))) m").monospacedDigit()
                Spacer()
                resize(item, image, by: 1 / 1.2, symbol: "minus", label: "Smaller")
                resize(item, image, by: 1.2, symbol: "plus", label: "Larger")
                Button {
                    ar.turnPhoto(item)
                } label: {
                    barSymbol("rotate.left")
                }
                .accessibilityLabel("Rotate Photo")
                .accessibilityIdentifier("drawing.rotate")
            }
        }
    }
    private func resize(
        _ item: Drawing, _ image: SpatialImage, by factor: Float, symbol: String, label: LocalizedStringKey
    ) -> some View {
        let larger = max(image.width, image.height) * factor
        return Button {
            ar.change(item) {
                $0.image?.width = image.width * factor
                $0.image?.height = image.height * factor
            }
        } label: {
            barSymbol(symbol)
        }
        .disabled(larger > 3 || min(image.width, image.height) * factor < 0.04)
        .accessibilityLabel(Text(label))
    }
}
