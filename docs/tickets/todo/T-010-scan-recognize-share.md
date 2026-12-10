# T-010 Scan, recognize and share a room

- Status: in progress · Priority: P0 · Who: together · Owner: — · Depends on: —
- Requirements: M3, G4, G5

## Description

The core of the app: scan a room, find the drawings again later, also after the room changed and on another phone. An agent builds; H-001 measures on real phones.

## Tasks

- [x] Finding a room again is guided like scanning it (2026-12-10): `RoomSearch` in `Core/`, `RoomSearchView`; both guides share `CoachViews`.
- [x] Less load in AR against random crashes (2026-12-10): collision shapes for the LiDAR mesh only while drawing, no mesh while viewing or once memory or heat is a problem, planes read five times a second instead of sixty, the saved map released after Finish, small thumbnails in lists. The cause was not confirmed by a crash report.
- [x] Debug-only developer panel (`AR/ARDebug.swift`): anchor geometry and origins, world origin, statistics, and a readout with a copy button (FPS, tracking, map status, feature points, planes, mesh anchors, thermal state, memory, phone and iOS). Everything off at launch; Release builds have none of it. Feature points and the LiDAR mesh are regular settings now (T-028).
- [x] Scanning is guided step by step (T-028). Recognizing shows feature points and detail bars; brief tracking limits (fast moves, too little detail while choosing a photo) keep the room recognized, only relocalizing or no tracking starts a new search.
- [x] Drawing: one Markup-style toolbar (Draw, Shape, Photo · freeze · undo · save, rarely used actions under More) and a labelled Done that closes at once when nothing is unsaved. Shapes (rectangle, circle, triangle, `DrawingShape`) replace tapped corners, level on walls and saved as areas. Photos upright (texture v runs up, as in the export) and rotatable in quarter turns. Points off the detected wall or floor are ignored (`DrawingGeometry.isOnSurface`).
- [x] Drawings are listed on the room screen and deleted there without AR (`DrawingListView`).
- [ ] **Before H-001:** add to the readout what H-001 records: scan time, map size, seconds until recognized, and how far the restored anchor is from the assumed position (today the app ignores its position).
- [ ] **After H-001, if drawings are offset:** place them relative to the restored anchor instead of the identity.
- [ ] **After H-001:** "Update scan" for changed rooms: recognize with the old map, keep scanning, save a new map with the same `coordinate_id`, keep drawings and allow undo. Today a scan already on the server is never replaced (`ScanMerge`).
- [ ] Tell users to place drawings on walls and fixed objects (`TrackingTipsView`); suggest "Update scan" after slow recognition.

## Acceptance criteria

- [ ] Unit tests: offset math, readout text, new map keeps drawings and `coordinate_id`, undo, saving without recognition refused.
- [ ] A Release build contains no readout.
- [ ] A human repeats the failed parts of H-001; result in STATUS.md.
