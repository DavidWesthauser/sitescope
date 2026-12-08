# T-027 Clean up: abandoned code, bugs and large files

- Status: in progress · Priority: P0 · Who: agent · Owner: — · Depends on: H-001
- Requirements: G5, G7, quality "Clean Code", "Lesbarkeit"

## Description

A smaller code base that both members can read and explain. The deletes wait for H-001, which shows whether old phones hold data of the removed kinds; the bugs and splits can start now.

## Tasks

- [x] Views only call `Store`: rename, describe and delete for projects, houses and rooms live in `Store`, which validates names (`DisplayName.validated` in `Core/Models.swift`); no view calls `Backend`.
- [x] **MVVM review (2026-12-08):** image cache and comment upload moved from `Store` into `ImageService` and `CommentService`; `RoomModelViewModel` for the 3D view; `Store` state `private(set)` with `report(_:)`; one observation model (`@Observable`); `Store` takes its server through `init`; voice view models out of `Views/`; `try?` in AR drawing, 3D scene and voice code commented; `ARScreen`, `ARController`, `CommentsView`, `AccessViews`, `CommonViews` split. Still over ~300 lines: `Store`, `ARController`, `ARController+Drawing`, `SyncEngine`, `Core/Scanning`. Other `try?` outside these files are not reviewed yet.
- [ ] **Delete:** printed markers and reference points (`Marker`, `Room.marker`, `reference_points`, `reference_notes`, `AlignmentMath`, `AlignmentMethod` in `Core/Models.swift` and `Core/Spatial.swift`). Old JSON keys are ignored, so no legacy types are needed.
- [ ] **Delete:** drawing kinds `marker`, `text`, `arrow` with `draftText`, `addArrow`, `ArrowGeometry`. Convert such drawings on load first if H-001 found any: an unknown kind makes the whole local file unreadable.
- [ ] **Delete:** code only tests use (`ARController.confirm()`, `ScanVisualization.rotate`, `ScanProgress.stage`, `horizontalCount`, `verticalCount`) and AR extras dropped in H-002. Move test fixtures off `.text`.
- [ ] **Rename types by role (proposed 2026-12-08, decide as a team first):** `Store` → `AppViewModel`, `ARController` → `ARViewModel`, `RoomModelViewModel`/`RoomModelView`/`RoomModelScene` → `Room3DViewModel`/`Room3DView`/`Room3DScene`, `LanguageSettingsModel` → `LanguageSettingsViewModel`, `Backend` → `SupabaseClient`, `RemoteStore` → `SupabaseService`, `Connectivity` → `ConnectivityMonitor`, optionally `SyncEngine` → `SyncService`; protocols `RemoteFiles` → `RemoteFileStorage`, `CommentRemote` → `CommentBackend`, `AccessManagement` → `AccessManaging`; Core `Annotation` → `Drawing` (JSON keys unchanged) and `RoomModel` → `RoomGeometry`. One commit per rename; no persisted identifier changes.
- [ ] **Rename:** `ARScreen`'s `manager` flag to `canEdit` (it is `AccessLevel.canContribute`), and the "manager" wording in AR error texts.
- [ ] **Bugs:**
  - Deleting a room, house or project leaves its files in the phone's `assets/` folder and in the storage-bucket.
  - A sign-up reply the app can't read shows "check your email" (`Backend.authenticate`).
  - The 100 MB limit is checked after the whole file was downloaded (`Backend.download`).
  - The scan photo hint in `ARScreen` says it is "included when the project is exported"; export was removed.
- [ ] **Split:** `ARScreen.swift` (about 700 lines) and `ARController.swift` without behavior change; share one raycast helper; name the limits.

## Acceptance criteria

- [ ] Unit test: an old local file with removed fields and kinds still opens.
- [ ] One test per bug; no file another drawing uses is removed.
- [ ] Unit test for `DisplayName` (trimming, empty, too long).
- [ ] Existing tests pass unchanged after the split.
- [ ] Lint, `swift test` and simulator tests pass.
