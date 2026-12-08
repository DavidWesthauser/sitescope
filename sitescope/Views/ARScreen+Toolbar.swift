import PhotosUI
import RealityKit
import SwiftUI

/// The bottom controls while drawing: tools, shapes, image size, hints.
extension ARScreen {
    @ViewBuilder var bottomControls: some View {
        if ar.localization.state == .aligned {
            if mode == .editing {
                if scanMore {
                    VStack(spacing: 10) {
                        Text("Move around missed walls and corners.").font(.caption)
                        Button("Done Scanning") {
                            scanMore = false
                            ar.showSurfaceGuides = false
                        }.buttonStyle(.borderedProminent).prominentLabelContrast()
                    }.padding(12).frame(maxWidth: .infinity).background(
                        .regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                } else {
                    VStack(spacing: 8) {
                        if let replacing {
                            HStack {
                                Text("Moving \(DrawingListView.name(of: replacing.kind))").font(
                                    .subheadline.weight(.semibold))
                                Spacer()
                                Button("Cancel") {
                                    self.replacing = nil
                                    ar.cancelImageRequest()
                                    ar.clearDraft()
                                    ar.resumeCamera()
                                }
                            }.padding(.horizontal, 14).frame(minHeight: 44).background(.regularMaterial, in: Capsule())
                        }
                        if ar.tool == .image, ar.draftImage != nil { imageWidthRow }
                        if ar.tool == .area { shapePicker }
                        hint
                        drawingToolbar
                    }
                }
            }
        } else {
            HStack(spacing: 10) {
                if ar.mapAvailable {
                    if ar.localization.state == .failed {
                        Button("Keep Searching") { ar.continueSearching() }.buttonStyle(.borderedProminent)
                            .prominentLabelContrast()
                    }
                    Button("Restart Recognition") { ar.startMap() }.buttonStyle(.bordered).disabled(!ar.ready)
                } else if ar.ready {
                    Text("This room has no scan yet. Ask the person responsible to scan it.").font(.caption)
                } else {
                    ProgressView().accessibilityLabel("Starting camera")
                }
            }
            .padding(12).frame(maxWidth: .infinity)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    /// One line that says what to do with the chosen tool.
    var hint: some View {
        Label(hintText.localized, systemImage: ar.drawingPlane == nil ? "hand.point.up.left" : "lock.fill")
            .font(.caption.weight(.medium)).lineLimit(2).multilineTextAlignment(.center)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
    }
    var hintText: String {
        if ar.imageLoading { return "Loading photo…" }
        if !ar.trackingNormal { return ar.surfaceTarget }
        switch ar.tool {
        case .area: return ar.draft.isEmpty ? "Drag on a surface to draw the shape" : "Drag again to redraw it, or save"
        case .image:
            return ar.draftImage == nil ? "Choose a photo" : "Tap a surface to place the photo"
        default:
            return ar.draft.isEmpty ? "Drag on a surface to draw" : "Keep drawing, or save"
        }
    }

    /// Rectangle, circle or triangle; the drawn shape changes with it.
    var shapePicker: some View {
        HStack(spacing: 4) {
            ForEach(DrawingShape.allCases) { shape in
                let selected = ar.shape == shape
                Button {
                    ar.shape = shape
                } label: {
                    Image(systemName: Self.symbol(of: shape)).symbolVariant(selected ? .fill : .none)
                        .font(.title3).frame(width: 52, height: 44)
                        .background(
                            selected ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.clear), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Self.name(of: shape))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("drawing.shape.\(shape.rawValue)")
            }
        }
        .padding(.horizontal, 6).background(.regularMaterial, in: Capsule())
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
    var imageWidthRow: some View {
        HStack(spacing: 10) {
            if let image = ar.draftImage {
                Image(uiImage: image).resizable().scaledToFit().frame(width: 36, height: 32).accessibilityHidden(true)
                Text("\(ar.imageWidth, format: .number.precision(.fractionLength(2))) m")
                    .font(.subheadline.monospacedDigit())
                Spacer(minLength: 4)
                let maximum = min(Float(3), 3 / Float(image.size.height / image.size.width))
                Stepper("Photo width", value: $ar.imageWidth, in: min(0.05, maximum)...maximum, step: 0.05)
                    .labelsHidden().fixedSize()
                Button {
                    ar.imageQuarterTurns += 1
                } label: {
                    Image(systemName: "rotate.left").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Rotate Photo")
                .accessibilityIdentifier("drawing.rotate")
            }
        }
        .padding(.horizontal, 14).frame(minHeight: 44).background(.regularMaterial, in: Capsule())
    }

    /// Tools on the left, then freeze, undo and save, as in Markup.
    var drawingToolbar: some View {
        HStack(spacing: 4) {
            toolButton(.line, title: "Draw", symbol: "scribble")
            toolButton(.area, title: "Shape", symbol: "square.on.circle")
            toolButton(.image, title: "Photo", symbol: "photo")
            Divider().frame(height: 28).padding(.horizontal, 4)
            Button {
                ar.freezeView()
            } label: {
                Image(systemName: ar.frozenFrame == nil ? "pause.circle" : "play.circle")
                    .frame(width: 44, height: 44)
            }
            .disabled(ar.lockingView || !ar.trackingNormal || (ar.frozenFrame == nil && !ar.targetReady))
            .accessibilityLabel(ar.frozenFrame == nil ? "Freeze View" : "Live Camera")
            .accessibilityHint("A frozen view lets you draw without holding the iPhone still.")
            .accessibilityIdentifier("drawing.lock")
            Button {
                if ar.draft.isEmpty && ar.drawingPlane != nil { ar.clearDraft() } else { ar.undoPoint() }
            } label: {
                Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44)
            }
            .disabled(ar.draft.isEmpty && ar.drawingPlane == nil)
            .accessibilityLabel("Undo")
            .contextMenu {
                Button("Clear Drawing", systemImage: "trash", role: .destructive) { ar.clearDraft() }
            }
            Spacer(minLength: 4)
            Button {
                saveDrawing()
            } label: {
                Image(systemName: "checkmark").font(.headline).frame(width: 44, height: 44)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.circle).prominentLabelContrast()
            .disabled(ar.draft.isEmpty || saving || ar.imageLoading || (ar.tool == .image && ar.imageData == nil))
            .accessibilityLabel("Save Drawing")
            .accessibilityIdentifier("drawing.save")
        }
        .font(.title3)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.regularMaterial, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawing.tools")
    }

    func toolButton(_ kind: AnnotationKind, title: LocalizedStringKey, symbol: String) -> some View {
        let selected = ar.tool == kind
        return Button {
            if selected && kind == .image { pickingPhoto = true } else { selectTool(kind) }
        } label: {
            Image(systemName: symbol)
                .symbolVariant(selected ? .fill : .none)
                .frame(width: 44, height: 44)
                .background(selected ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.clear), in: Circle())
        }
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(kind == .image ? "drawing.image" : "drawing.tool.\(kind.rawValue)")
    }
    func selectTool(_ kind: AnnotationKind) {
        guard kind == ar.tool || ar.draft.isEmpty else {
            ar.report("Save or clear the current drawing first.")
            return
        }
        if kind != .image && ar.tool == .image { ar.cancelImageRequest() }
        ar.tool = kind
        if kind == .image && ar.draftImage == nil { pickingPhoto = true }
    }
}
