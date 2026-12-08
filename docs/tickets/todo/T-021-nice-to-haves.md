# T-021 NICE-TO-HAVEs

- Status: in progress · Priority: P3 · Who: together · Owner: — · Depends on: H-002, T-015
- Requirements: N1, N2, N3, N4

## Description

Optional extras; they count only with at least 40 of 50 MUST points. H-002 picks which to build, and unpicked ones are deleted here.

## Tasks

- [x] **Language (N1):** String Catalog with English and German (all texts and the camera/microphone permission texts). Settings > Language: tap a language or iPhone Language and the whole app switches at once; iOS keeps the choice for dates and system texts (`AppLanguage`, `LanguageSettingsViewModel`, `LanguageOverride`, `LocalizationTests`).
- [ ] **LiDAR (N2):** the live mesh is on by default on LiDAR iPhones (Settings > Scanning): shown while scanning, and freehand points land on it and are saved as ordinary room-coordinate points, so non-LiDAR phones show them unchanged. Left: the mesh as an extra file in room coordinates for the 3D view; a human checks curved drawing on a Pro iPhone and views the stroke on a non-LiDAR iPhone.
- [x] **Export (N3):** USDZ (pinned photos as textures; `usdchecker --arkit` passes) and OBJ from the 3D view (`RoomExport`, `RoomExportTests`, T-009).
- [ ] **Export (N3), rest:** AR walkthrough video to Photos; optionally the scan's camera images as wall textures (needs camera frames saved while scanning).
- [ ] **2FA (N4):** Supabase TOTP enroll, verify on sign-in, remove.
- [ ] **Live progress (mockup):** activity feed and progress per room.

## Acceptance criteria

- [ ] Each built extra has a test and an entry in the README list.
- [ ] LiDAR, if built, was checked by a human on a Pro iPhone and a non-LiDAR iPhone.
