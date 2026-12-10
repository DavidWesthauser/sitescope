import PhotosUI
import RealityKit
import SwiftUI

/// The top bar and the status card while drawing and walking through.
extension ARScreen {
    // MARK: Drawing and walkthrough controls

    /// Done (back to the room), the room name and a menu with everything that is rarely needed, like Markup.
    var topBar: some View {
        HStack(spacing: 8) {
            Button {
                requestClose()
            } label: {
                Text("Done").font(.body.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 36)
                    .background(.tint.opacity(0.25), in: Capsule())
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Closes AR and goes back to the room.")
            .accessibilityIdentifier("ar.done")
            Text(room.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
            Menu {
                moreMenu
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("More")
            .accessibilityIdentifier("drawing.more")
        }
        .padding(.horizontal, 8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder var moreMenu: some View {
        if ar.localization.state == .aligned {
            if mode == .editing {
                Button(scanMore ? "Stop Scanning" : "Scan More Surfaces", systemImage: "viewfinder") {
                    ar.resumeCamera()
                    scanMore.toggle()
                    ar.showSurfaceGuides = scanMore
                }
                if ar.tool != .line {
                    Button("Place at Crosshair", systemImage: "scope") {
                        ar.capture(distance: manualDistance ? Float(distance) : nil)
                    }
                    .disabled(
                        !ar.trackingNormal
                            || (manualDistance && (!distance.isFinite || distance < 0.1 || distance > 10)))
                    Button("Placement Settings", systemImage: "ruler") { showingPlacement = true }
                }
                if ar.tool == .image {
                    Button("Choose Photo from Files", systemImage: "folder") { importing = true }
                }
            } else {
                Toggle("Show Surface Outlines", systemImage: "square.dashed", isOn: $ar.showSurfaceGuides)
            }
        }
        Button("Restart Recognition", systemImage: "arrow.clockwise") { ar.startMap() }.disabled(!ar.ready)
    }

    /// Recognition state, the saved viewpoint and image loading. Hidden while drawing works normally.
    var showsStatusCard: Bool {
        ar.localization.state != .aligned || (ar.ready && !ar.trackingNormal) || ar.loadingSavedImages
            || ar.hiddenImageCount > 0
    }

    var statusCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(
                statusTitle.localized,
                systemImage: ar.localization.state == .aligned ? "checkmark.circle.fill" : "viewfinder"
            )
            .font(.subheadline.weight(.semibold))
            if ar.localization.state != .aligned {
                Text(ar.guidance.localized).font(.caption).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                if ar.mapAvailable { DetailSignal(level: ar.scan.detailLevel) }
            }
            // Like Apple's relocalization sample, show the saved view right away instead of behind a button.
            if ar.localization.state != .aligned, room.scan_guide_jpeg != nil {
                Button {
                    if scanGuideImage != nil {
                        showingScanGuide = true
                    } else {
                        ar.report(
                            "The saved viewpoint photo could not be opened. Continue looking for familiar room details."
                        )
                    }
                } label: {
                    HStack(spacing: 10) {
                        if let scanGuideImage {
                            Image(uiImage: scanGuideImage).resizable().scaledToFill().frame(width: 44, height: 58)
                                .clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityHidden(true)
                        } else {
                            Image(systemName: "photo").frame(width: 44)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Match this saved view").font(.caption.weight(.semibold))
                            Text("Tap to enlarge").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }.buttonStyle(.plain).frame(minHeight: 44, alignment: .leading).accessibilityIdentifier(
                    "room.scanGuide")
            }
            if ar.loadingSavedImages {
                Text("Loading image instructions…").font(.caption).foregroundStyle(.secondary)
            }
            if ar.hiddenImageCount > 0 {
                Text(
                    "\(ar.hiddenImageCount) image instructions shown as outlines to save memory. Their tasks stay in the list."
                ).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

/// How much trackable detail the camera sees, as signal bars. Recognition needs the details the scan saved, so
/// more bars mean a better chance; the yellow feature points on screen are the same details.
struct DetailSignal: View {
    let level: Int
    var body: some View {
        HStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<4, id: \.self) { bar in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(bar < level ? AnyShapeStyle(color) : AnyShapeStyle(.white.opacity(0.25)))
                        .frame(width: 5, height: CGFloat(6 + bar * 4))
                }
            }
            .animation(.easeOut(duration: 0.2), value: level)
            Text(
                level >= 3
                    ? "Good detail – hold still"
                    : level >= 1
                        ? "Some detail – sweep slowly over edges and objects"
                        : "Too little detail – point at furniture, a door frame or a picture, and turn on the light"
            )
            .font(.caption.weight(.medium)).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Visible detail: \(level) of 4"))
    }
    private var color: Color { level >= 3 ? .mint : level >= 1 ? .yellow : .orange }
}
