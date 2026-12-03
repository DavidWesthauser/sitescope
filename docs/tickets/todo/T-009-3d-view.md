# T-009 3D view of a saved room

- Status: in progress · Priority: P0 · Who: together · Owner: — · Depends on: —
- Requirements: M3 (second half)

## Description

Open a scanned room anywhere as an interactive 3D model with its drawings, without the camera. The data is what the room already has: the scanned surfaces (`Room.surfaces`) and the drawings in room coordinates. Camera-only phones have no mesh, so the model is built from the surfaces.

## Tasks

- [x] Mesh code in `sitescope/Core/MeshBuilders/` without ARKit: `RoomModel` (surfaces filled by ear clipping on both sides, outlines, drawings as tubes, bounds), `TubeMesh` shared with the AR screen's strokes.
- [x] Viewer (`RoomModelView`, RealityKit without camera): one finger turns, two fingers move, pinch zooms, double tap or Reset View goes back (`OrbitCamera`); lines, areas and photos at their AR positions.
- [x] "View in 3D" on the room screen whenever the room has surfaces or drawings, also offline and on phones without AR; empty state; fixture room (`RoomModelFixture`) for the preview and tests.
- [ ] Look at the view in the simulator or on a phone: colours in light and dark mode, readable from inside and outside the room.

## Acceptance criteria

- [x] Unit tests: triangulation, surface and drawing positions, bounds, empty room, camera limits, shared tube (`RoomModelTests`).
- [x] Layout test with the fixture room; existing AR tests stay green (`RoomModelViewTests`, `ARLayoutTests`).
- [ ] A human compares the 3D view of a real scanned room with AR on a phone (H-005).
