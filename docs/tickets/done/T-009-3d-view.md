# T-009 3D view of a saved room

- Status: done · Priority: P0 · Who: together · Owner: — · Depends on: —
- Requirements: M3 (second half), N3

## Description

Open a scanned room anywhere as an interactive 3D model with its drawings, without the camera, and export it. The data is what the room already has: the scanned surfaces (`Room.surfaces`) and the drawings in room coordinates. Camera-only phones have no mesh, so the model is built from the surfaces; by default it is cleaned up (`RoomShell`), because ARKit's planes without LiDAR overshoot and come in fragments.

## Tasks

- [x] Mesh code in `sitescope/Core/MeshBuilders/` without ARKit: `RoomModel` (surfaces filled by ear clipping on both sides, outlines, drawings as tubes, ceilings faint, bounds), `TubeMesh` shared with the AR screen's strokes.
- [x] Viewer (`RoomModelView`, RealityKit without camera) full screen from the room screen with Done, so an edge swipe can't leave it: one finger turns, two fingers move, pinch zooms, double tap or Reset View goes back (`OrbitCamera`). Lines, shapes and photos at their AR positions; photos load before the model shows.
- [x] Cleaned-up room by default (`RoomShell`): wall fragments merged into panels from floor to ceiling, one floor under the walls, the ceiling from a scanned ceiling or where walls end together, tables kept. "As Scanned" shows the raw surfaces.
- [x] Export from the share button: USDZ with the pinned photos as textures (`RoomExport`, `StoredZip`; `usdchecker --arkit` passes) or OBJ with MTL. Walls are coloured, not textured: the scan keeps surface outlines, not camera images.
- [x] "View in 3D" on the room screen whenever the room has surfaces or drawings, also offline and on phones without AR; empty state; fixture room (`RoomModelFixture`) for the preview and tests.

## Acceptance criteria

- [x] Unit tests: triangulation, surface and drawing positions, bounds, empty room, camera limits, shared tube (`RoomModelTests`); clean-up, ceiling and floor from wall edges (`RoomShellTests`); USDZ layout, CRC and OBJ (`RoomExportTests`).
- [x] Layout test with the fixture room; existing AR tests stay green (`RoomModelViewTests`, `ARLayoutTests`).
- The phone checks (matches AR, readable in light and dark mode, the export opens in Quick Look) are in H-005.
