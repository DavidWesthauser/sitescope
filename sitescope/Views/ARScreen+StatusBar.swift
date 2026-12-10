import PhotosUI
import RealityKit
import SwiftUI

/// Finding the room again, then the top bar and the status card while drawing and walking through.
extension ARScreen {
    // MARK: Finding the room

    /// The same kind of guide as for scanning, until the room is recognized.
    var searchOverlay: some View {
        CoachOverlay {
            Button {
                requestClose()
            } label: {
                Text("Cancel").coachBarCapsule()
            }
            .accessibilityHint("Closes AR and goes back to the room.")
            .accessibilityIdentifier("search.cancel")
            Spacer()
        } guide: {
            RoomSearchView(
                search: ar.search, trackingIssue: ar.trackingIssue, ready: ar.ready, hasScan: ar.mapAvailable,
                timedOut: ar.localization.searchTimedOut, justScanned: ar.scannedThisSession,
                photo: scanGuideImage, showPhoto: { showingScanGuide = true }, restart: { ar.startMap() })
        }
    }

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
        Button("Restart Recognition", systemImage: "arrow.clockwise") { ar.startMap() }.disabled(!ar.ready)
    }

    /// Tracking trouble and image loading. Hidden while drawing works normally.
    var showsStatusCard: Bool {
        (ar.ready && !ar.trackingNormal) || ar.loadingSavedImages || ar.hiddenImageCount > 0
    }

    var statusCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            if !ar.trackingNormal {
                Label(ar.trackingIssue.title.localized, systemImage: "viewfinder")
                    .font(.subheadline.weight(.semibold))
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
