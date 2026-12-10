# T-028 Guided scan

- Status: done · Priority: P2 · Who: agent · Owner: — · Depends on: —
- Requirements: M3, G4

## Description

Guide a scan so the room is really captured, also on iPhones without LiDAR, where plain walls have few feature points. The user goes through five steps in order and moves on with Next (or Next Anyway, e.g. at a window); the app never jumps ahead. Each step's check only advises; Finish needs only tracking, a room map and a surface.

## Tasks

- [x] Steps `ScanStage`: floor or ceiling (2 m² of either, or walls ending together at the ceiling edge), walls (twelve 30° sectors around the start closed by walls swept 1.2 m high, 75 % needed, any number of walls), three spots, four directions held 1.5 s, connect (ARKit's `.mapped` and a detailed corner). Checks in `ScanChecklist` and `ScanProgress` (`isDone`, `progress(of:)`, `canSave`).
- [x] Guide (`ScanCoachView`): a large arrow toward what is missing (a wall to sweep up, the largest gap, a missing direction, with degrees), the step's instruction, a progress bar, Back / Next / Next Anyway, and the step bar. Orange markers in the room at the target (`ARController+ScanGuides`).
- [x] Captured surfaces filled while scanning: floor blue, ceiling purple, walls green. Ceilings are marked (`SurfacePatch.ceiling`, optional; old scans read as no ceiling).
- [x] ARKit's feature points while scanning and while recognizing a room, with detail bars during recognition; the LiDAR mesh while scanning on LiDAR iPhones. Both on by default, in Settings > Scanning.
- [x] Nothing changes in what is saved in the map.

## Acceptance criteria

- [x] Unit tests: checklist, wall coverage and target, ceiling from wall edges, stages never block each other, turn to the missing direction, detail level (`RoomShellTests`, `ScanChecklistTests`, `ScanCoverageTests`, `SpatialTests`).
- The phone check (the guide is clear, surfaces and points readable, scanning stays smooth) is in H-001.
