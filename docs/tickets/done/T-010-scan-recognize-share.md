# T-010 Scan, recognize and share a room

- Status: done · Priority: P0 · Who: together · Owner: — · Depends on: —
- Requirements: M3, G4, G5

## Description

The core of the app: scan a room, find the drawings again later, also after the room changed and on another phone. An agent builds; H-001 measures on real phones.

## Tasks

- [x] Finding a room again is guided like scanning it (2026-12-10): `RoomSearch` in `Core/`, `RoomSearchView`; both guides share `CoachViews`.
- [x] Drawing lands on every scanned surface (2026-12-10): touches use the saved scan and whole walls where ARKit sees no plane right now, a failed stroke no longer ties the next one to the same wall, and misses show as a short hint instead of an alert. The LiDAR mesh is removed.
- [x] Drawings save themselves, with undo, eight colours and a card for a touched drawing (colour or size, move, delete), also while only looking (2026-12-10). Placing at the crosshair and by measured distance are removed.
- [x] A select tool: touch a drawing to select it, drag to move it (also to another wall), bin at the top right. Losing tracking, such as while choosing a photo, no longer means recognizing the room again (2026-12-10).
- [x] Debug-only developer panel (`AR/ARDebug.swift`): anchor geometry and origins, world origin, statistics, and a readout with a copy button (FPS, tracking, map status, feature points, planes, mesh anchors, thermal state, memory, phone and iOS). Everything off at launch; Release builds have none of it. Feature points and the LiDAR mesh are regular settings now (T-028).
- [x] Scanning is guided step by step (T-028). Recognizing shows feature points and detail bars; brief tracking limits (fast moves, too little detail while choosing a photo) keep the room recognized, only relocalizing or no tracking starts a new search.
- [x] Drawing: one Markup-style toolbar (Draw, Shape, Photo · freeze · undo · save, rarely used actions under More) and a labelled Done that closes at once when nothing is unsaved. Shapes (rectangle, circle, triangle, `DrawingShape`) replace tapped corners, level on walls and saved as areas. Photos upright (texture v runs up, as in the export) and rotatable in quarter turns. Points off the detected wall or floor are ignored (`DrawingGeometry.isOnSurface`).
- [x] Drawings are listed on the room screen and deleted there without AR (`DrawingListView`).

## Acceptance criteria

- [x] A Release build contains no readout (`AR/ARDebug.swift` is `#if DEBUG`).
- [x] A human repeats the failed parts of H-001; result in STATUS.md.

## Not done (decided 2026-12-20)

- Extra readout values for H-001 (scan time, map size, time to recognize, anchor offset).
- Placing drawings relative to the restored anchor; drawings were not offset on the test phones.
- "Update scan" for changed rooms; a changed room is scanned as a new room.
- A hint to place drawings on walls and fixed objects and to suggest "Update scan".
- Unit tests for offset math and "Update scan" (not built).
