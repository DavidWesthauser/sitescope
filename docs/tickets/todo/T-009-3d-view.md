# T-009 3D view of a saved room

- Status: todo · Priority: P0 · Who: agent · Owner: — · Depends on: —
- Requirements: M3 (second half)

## Description

Open a scanned room anywhere as an interactive 3D model with its drawings, without the camera. The data is what the room already has: the scanned surfaces (`RoomScan.surfaces`, `RoomSurfaceModel`) and the drawings in room coordinates. Camera-only phones have no mesh, so the model is built from the surfaces.

## Tasks

- [ ] Mesh code moves to `sitescope/Core/MeshBuilders/` without ARKit and is shared with AR; reuse `RoomSurfaceModel` and `ScanMiniature` if they fit.
- [ ] Viewer with orbit, pan, zoom and reset; drawings (lines, areas, images) at their AR positions.
- [ ] "View in 3D" on the room screen, also offline; empty state for a room without a scan; fixture room for the simulator.

## Acceptance criteria

- [ ] Unit tests: builders, drawing position equals the AR position, empty room.
- [ ] Layout test with the fixture room; existing AR tests stay green.
