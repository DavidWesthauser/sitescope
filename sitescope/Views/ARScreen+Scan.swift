import PhotosUI
import RealityKit
import SwiftUI

/// The scan overlay: guidance, progress and the controls while a room is scanned.
extension ARScreen {
    var scanOverlay: some View {
        ZStack {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom).frame(
                    height: 180)
                Spacer()
                LinearGradient(colors: [.clear, .black.opacity(0.18)], startPoint: .top, endPoint: .bottom).frame(
                    height: 180)
            }.ignoresSafeArea().allowsHitTesting(false)
            VStack(spacing: 12) {
                HStack {
                    Button {
                        requestClose()
                    } label: {
                        Text("Cancel").padding(.horizontal, 14).frame(minHeight: 36)
                            .background(.ultraThinMaterial, in: Capsule())
                            .frame(minHeight: 44)
                    }
                    .accessibilityHint("Leaves the scan without saving it.")
                    .accessibilityIdentifier("scan.cancel")
                    Spacer()
                    Button {
                        saveRoom()
                    } label: {
                        Text("Finish").fontWeight(.semibold).padding(.horizontal, 18).frame(minHeight: 36)
                            .foregroundStyle(ar.scan.canFinish ? Color.black : .white)
                            .background(
                                ar.scan.canFinish ? AnyShapeStyle(Color.mint) : AnyShapeStyle(.ultraThinMaterial),
                                in: Capsule()
                            )
                            .frame(minHeight: 44)
                    }.disabled(!ar.scan.canSave || ar.saving).opacity(ar.scan.canSave && !ar.saving ? 1 : 0.5)
                        .accessibilityIdentifier("scan.finish")
                        .animation(.easeInOut(duration: 0.25), value: ar.scan.canFinish)
                }.font(.body).buttonStyle(.plain).shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                ScanCoachView(
                    progress: ar.scan, stage: $ar.scanStage, trackingIssue: ar.trackingIssue, ready: ar.ready,
                    saving: ar.saving, finish: saveRoom, showOptions: { showingScanOptions = true }
                )
                .background {
                    // Mapping places nothing, but the aim point keeps the surface readout centred.
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: CameraAimPreference.self,
                            value: CGPoint(x: proxy.frame(in: .global).midX, y: proxy.frame(in: .global).midY))
                    }
                    .allowsHitTesting(false)
                }
            }.padding(.horizontal, 20).padding(.bottom, 8)
        }.foregroundStyle(.white)
            .sheet(isPresented: $showingScanOptions) {
                NavigationStack {
                    Form {
                        Section("Scan progress") {
                            LabeledContent(
                                "Floor or ceiling", value: (ar.scan.checklist.floor ? "Found" : "Missing").localized)
                            LabeledContent(
                                "Walls",
                                value: ar.scan.checklist.wallCoverage.formatted(.percent.precision(.fractionLength(0))))
                            LabeledContent("Room map", value: (ar.scan.mapComplete ? "Ready" : "Building").localized)
                            LabeledContent(
                                "Directions",
                                value: String(format: "%lld of 4".localized, ar.scan.coverage.headings.count))
                            LabeledContent(
                                "Positions",
                                value: String(format: "%lld of 3".localized, min(ar.scan.coverage.positions.count, 3)))
                            LabeledContent(
                                "Visible detail",
                                value: ar.scan.hasUsefulFeatures ? "Enough for this view" : "Find more texture")
                            LabeledContent(
                                "Surface outlines",
                                value: String(format: "%lld nearby".localized, ar.scan.surfaces.count))
                            Text(
                                "Pause for about a second at each textured view. Each bar records a viewing direction, not a completed wall. Visit three positions at least 0.5 m apart. The miniature shows detected patches, not proof of complete room coverage."
                            ).font(.footnote).foregroundStyle(.secondary)
                        }
                        Section("Tracking") {
                            if ar.renderingReduced {
                                Text(
                                    "Scan detail was reduced to limit rendering work. Finish this room before scanning another. Your map and drawings are retained."
                                ).font(.footnote)
                            }
                            Text(
                                (ar.trackingIssue == .none
                                    ? "Tracking is stable. Continue scanning from overlapping viewpoints."
                                    : ar.trackingIssue.instruction).localized)
                            Button("Restart scan", role: .destructive) { restartingScan = true }
                        }
                        Section("Room recognition") {
                            Toggle("Save a viewpoint photo", isOn: $ar.saveScanGuide).disabled(!ar.canChangeScanGuide)
                            Text(
                                ar.canChangeScanGuide
                                    ? "A small photo helps a technician find a familiar view. It is included when the project is exported."
                                    : "This save attempt already captured its map and photo. Restart the scan to change the photo choice."
                            )
                            .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .confirmationDialog(
                        "Restart and discard this unsaved scan?", isPresented: $restartingScan,
                        titleVisibility: .visible
                    ) {
                        // Stays destructive: restarting discards the unsaved scan progress.
                        Button("Restart scan", role: .destructive) {
                            showingScanOptions = false
                            ar.startMapping()
                        }
                        Button("Cancel", role: .cancel) {}
                    }
                    .navigationTitle("Scan options").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showingScanOptions = false } }
                    }
                }
            }
    }
}
