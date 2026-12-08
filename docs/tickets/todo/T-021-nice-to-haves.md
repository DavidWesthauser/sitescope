# T-021 NICE-TO-HAVEs

- Status: todo · Priority: P3 · Who: together · Owner: — · Depends on: H-002, T-015
- Requirements: N1, N2, N3, N4

## Description

Optional extras; they count only with at least 40 of 50 MUST points. H-002 picks which to build, and unpicked ones are deleted here.

## Tasks

- [x] **Language (N1):** String Catalog with English and German (all texts and the camera/microphone permission texts); Settings > Language shows the languages and opens the per-app language in iOS Settings (`AppLanguage`, `LanguageSettingsModel`, `LocalizationTests`).
- [ ] **LiDAR (N2):** the live mesh is on by default on LiDAR iPhones (Settings > Scanning): shown while scanning, and freehand points land on it and are saved as ordinary room-coordinate points, so non-LiDAR phones show them unchanged. Left: the mesh as an extra file in room coordinates for the 3D view; a human checks curved drawing on a Pro iPhone and views the stroke on a non-LiDAR iPhone.
- [ ] **Export (N3):** done: USDZ (pinned photos as textures; `usdchecker --arkit` passes) and OBJ from the 3D view (`RoomExport`, `RoomExportTests`). Left: AR walkthrough video to Photos. Walls can't be textured: the scan keeps surface outlines, not camera images.
- [ ] **2FA (N4):** Supabase TOTP enroll, verify on sign-in, remove.
- [ ] **Live progress (mockup):** activity feed and progress per room.

## Acceptance criteria

- [ ] Each built extra has a test and an entry in the README list.
- [ ] LiDAR, if built, was checked by a human on a Pro iPhone and a non-LiDAR iPhone.
