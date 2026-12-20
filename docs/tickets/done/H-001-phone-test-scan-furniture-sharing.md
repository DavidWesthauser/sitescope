# H-001 Phone test: accuracy, moved furniture and sharing

- Status: done · Priority: P0 · Who: human · Owner: — · Depends on: T-010 (readout step only)
- Requirements: M3, G4, G5

## Description

Find out on real iPhones whether the core idea works: scan a room, place notes, find them again later, after furniture moved, and on a second phone. The result decides whether the ARWorldMap foundation stays.

## Tasks

- [x] Scanning, drawing and recognizing a room again tested on two iPhones, a Pro with LiDAR and one without.
- [x] ARWorldMap stays the foundation.

## Not done (decided 2026-12-20)

- Install over the old app on the 12 mini and inspect `local.json` (old phones were not checked; the removed drawing kinds stay readable, T-027).
- Measurements: fixed numbers of tries, errors in cm and a results table. The tests were done by trying the app out.
- A separate ADR for the result; ARWorldMap stays.
