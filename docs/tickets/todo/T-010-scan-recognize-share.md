# T-010 Scan, recognize and share a room

- Status: in progress · Priority: P0 · Who: together · Owner: — · Depends on: —
- Requirements: M3, G4, G5

## Description

The core of the app: scan a room, find the drawings again later, also after the room changed and on another phone. An agent builds; H-001 measures on real phones.

## Tasks

- [x] Debug-only developer panel (`AR/ARDebug.swift`): ARKit debug views (feature points, LiDAR mesh, anchor geometry and origins, world origin, statistics) and a readout with a copy button (FPS, tracking, map status, feature points, planes, mesh anchors, thermal state, memory, phone and iOS). Everything off at launch; Release builds have none of it.
- [ ] **Before H-001:** add to the readout what H-001 records: scan time, map size, seconds until recognized, and how far the restored anchor is from the assumed position (today the app ignores its position).
- [ ] **After H-001, if drawings are offset:** place them relative to the restored anchor instead of the identity.
- [ ] **After H-001:** "Update scan" for changed rooms: recognize with the old map, keep scanning, save a new map with the same `coordinate_id`, keep drawings and allow undo. Today a scan already on the server is never replaced (`ScanMerge`).
- [ ] Tell users to place drawings on walls and fixed objects (`TrackingTipsView`); suggest "Update scan" after slow recognition.

## Acceptance criteria

- [ ] Unit tests: offset math, readout text, new map keeps drawings and `coordinate_id`, undo, saving without recognition refused.
- [ ] A Release build contains no readout.
- [ ] A human repeats the failed parts of H-001; result in STATUS.md.
