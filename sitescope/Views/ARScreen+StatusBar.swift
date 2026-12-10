import PhotosUI
import RealityKit
import SwiftUI

/// Finding the room again, then the status card while drawing and looking.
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
