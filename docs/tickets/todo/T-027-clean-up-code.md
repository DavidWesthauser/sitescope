# T-027 Clean up: abandoned code, bugs and large files

- Status: in progress · Priority: P0 · Who: agent · Owner: — · Depends on: H-001
- Requirements: G5, G7, quality "Clean Code", "Lesbarkeit"

## Description

A smaller code base that both members can read and explain. The deletes wait for H-001, which shows whether old phones hold data of the removed kinds; the bugs and splits can start now.

## Tasks

- [x] Views only call `AppViewModel`: rename, describe and delete for projects, houses and rooms live in `AppViewModel`, which validates names (`DisplayName.validated` in `Core/Models.swift`); no view calls `SupabaseClient`.
- [x] **MVVM review (2026-12-08):** image cache and comment upload moved from `AppViewModel` into `ImageService` and `CommentService`; `Room3DViewModel` for the 3D view; `AppViewModel` state `private(set)` with `report(_:)`; one observation model (`@Observable`); `AppViewModel` takes its server through `init`; voice view models out of `Views/`; `try?` in AR drawing, 3D scene and voice code commented; `ARScreen`, `ARViewModel`, `CommentsView`, `AccessViews`, `CommonViews` split. Still over ~300 lines: `AppViewModel`, `ARViewModel`, `ARViewModel+Drawing`, `SyncService`, `Core/Scanning`. Other `try?` outside these files are not reviewed yet.
- [x] **Delete (2026-12-10):** printed markers and reference points (`Marker`, `Room.marker`, `reference_points`, `reference_notes`, `AlignmentMath`, `AlignmentMethod` in `Core/Models.swift` and `Core/Spatial.swift`). Old JSON keys are ignored, so no legacy types are needed.
- [ ] **Delete:** drawing kinds `marker`, `text`, `arrow` with `addArrow`, `ArrowGeometry`. Convert such drawings on load first if H-001 found any: an unknown kind makes the whole local file unreadable.
- [x] **Delete (2026-12-10):** code nothing or only tests used: `ScanStep`, `ScanProgress.nextStep`, `stepProgress`, `stage`, `horizontalCount`, `verticalCount`, `observedSurfaceCount`, `ScanCoverage.currentHeading`, `ScanVisualization.rotate`, `maximumBoundaryVertices`, `ARViewModel.confirm()`, `draftText`, `cachedImageTextureCount`, `cachedSurfaceCount`, and the pass-through actions `loadAnnotations`, `saveDrawing`, `uploadAsset` in `AppViewModel`; and what Periphery (dead code finder) reported, such as `commentCount` and `DrawingGeometry.outline`. `ScanStage` (the steps the user goes through) stays.
- [x] **MVVM (2026-12-10):** saving and deleting drawings, repositioning and saving the scan moved from `ARScreen` into `ARViewModel`; storage access and building the model from `Room3DView` into `Room3DViewModel`. No view reaches the storage any more.
- [ ] **Delete:** AR extras dropped in H-002.
- [x] **Rename types by role (2026-12-08):** `Store` → `AppViewModel` (variable `appModel`), `ARController` → `ARViewModel`, `RoomModelViewModel`/`RoomModelView`/`RoomModelScene` → `Room3DViewModel`/`Room3DView`/`Room3DScene`, `LanguageSettingsModel` → `LanguageSettingsViewModel`, `Backend` → `SupabaseClient`, `RemoteStore` → `SupabaseService`, `Connectivity` → `ConnectivityMonitor`, `SyncEngine` → `SyncService`; protocols `RemoteFiles` → `RemoteFileStorage`, `CommentRemote` → `CommentBackend`, `AccessManagement` → `AccessManaging`; Core `Annotation` → `Drawing`, `AnnotationKind` → `DrawingKind` (JSON keys unchanged) and `RoomModel` → `RoomGeometry`. No persisted identifier changed.
- [ ] **Rename:** `ARScreen`'s `manager` flag to `canEdit` (it is `AccessLevel.canContribute`), and the "manager" wording in AR error texts.
- [ ] **Bugs:**
  - Deleting a room, house or project leaves its files in the phone's `assets/` folder and in the storage-bucket.
  - A sign-up reply the app can't read shows "check your email" (`SupabaseClient.authenticate`).
  - The 100 MB limit is checked after the whole file was downloaded (`SupabaseClient.download`).
  - The scan photo hint in `ARScreen` says it is "included when the project is exported"; export was removed.
- [ ] **Split:** `ARViewModel.swift` without behavior change; share one raycast helper; name the limits.

## Acceptance criteria

- [ ] Unit test: an old local file with removed fields and kinds still opens. (Fields: done, kinds: open.)
- [ ] One test per bug; no file another drawing uses is removed.
- [x] Unit test for `DisplayName` (trimming, empty, too long).
- [ ] Existing tests pass unchanged after the split.
- [ ] Lint, `swift test` and simulator tests pass.
