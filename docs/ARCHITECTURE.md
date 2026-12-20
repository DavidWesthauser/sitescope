# Architecture

Native iOS 17+ app: SwiftUI, ARKit, RealityKit, no third-party iOS dependencies. Backend: Supabase (Postgres + RLS, Auth, Storage) via plain `URLSession`. Sign-in is required; signed in, the app works offline and syncs in the background. The database design is in [DATABASE_API.md](DATABASE_API.md) and `supabase/migrations/`.

## Layers

Model → service → view model → view, as in the rest of the code:

- **Model** (`sitescope/Core/`): pure value types and rules, no I/O, unit-tested. `Models` (project, house, room, drawing + validation), `Access` (levels and the permission table), `Sync` (field merge, conflict policy, queue rules), spatial and scanning math.
- **Services** (`sitescope/Services/`): storage and network. `LocalDataStore` (the account's file), `LocalRepository` (writes to the phone and queues), `SyncService` (upload queue, conflicts, download), `SupabaseService` (Supabase rows, files, rights; `RemoteService` is its protocol), `ImageService` (project, house and room images on the phone and in the bucket), `CommentService` (comments with their files), `SupabaseClient` (HTTP, Auth, Keychain session), `ConnectivityMonitor` (network path).
- **View models** (`sitescope/App/`, `@Observable`): `AppViewModel` (the state all screens show, input validation, the actions they trigger; actions in `AppViewModel+Records`, `AppViewModel+Sharing`, `AppViewModel+Sync`; its server comes in through `init`), `Room3DViewModel` (3D view: textures, export), `VoiceRecorder` and `VoicePlayer` (voice messages), and `ARViewModel` in `sitescope/AR/` for the AR screen (scanning, drawing, saving both). `AppViewModel+Screens` makes the last two and hands them the phone's storage. No file or network code in `AppViewModel`; state is `private(set)` and errors go through `report(_:)`.
- **Deliberate exception:** `ARViewModel` owns the `ARView` (and `Room3DViewModel` its scene), although views normally own UIKit views. The `ARView` holds the running AR session; if SwiftUI owned it, redrawing the screen could recreate it, and the scan in progress and the room's alignment would be lost. The session's delegate, its anchors and what is drawn belong together, so splitting them would only add indirection.
- **Views** (`sitescope/Views/`): SwiftUI only. They read a view model and call its actions; no `FileManager`, network or repository calls.

| Path | Responsibility |
|---|---|
| `App/SitescopeApp.swift` | Sign-in until signed in, then the project list; syncs when the app becomes active |
| `Views/ProjectListView`, `ProjectView`, `HouseView`, `RoomView` | Project → house → room, navigated by `Route` values |
| `Views/AccessViews`, `ResponsiblePicker` | People per scope, adding a person, the responsible person |
| `Views/SyncViews` | Row badge, bottom-bar status, notices |
| `Views/CommonViews`, `ImageHeader` | Name prompt, delete confirmation, list row; the image header with its picker |
| `Views/CommentsView` (+`Composer`), `CommentsSection`, `CommentMedia` | Comments with replies, photos and voice messages |
| `Views/Room3DView`, `Room3DScene` | 3D view of a room without the camera, USDZ/OBJ export |
| `Views/SignInView`, `SettingsView`, `AdministrationView` | Account, sync, appearance; admin tools |
| `Views/ARScreen` (+`Scan`, `+StatusBar`, `+Toolbar`) + `sitescope/AR/` | Scanning and drawing (`ARViewModel` with `+Session`, `+Drawing`, `+FrozenView`, `+Images`, `+SceneOptions`, `+Persistence`, `+Rendering`, `+Surfaces`, `+ScanGuides`) |
| `Views/ScanCoachView`, `RoomSearchView`, `CoachViews` | The guides for scanning a room and finding it again, and the parts they share |
| `sitescopeTests/` | Core tests (`swift test`) |
| `sitescopeAppTests/` | Service, sync (fake server with revisions), view model and AR layout tests |
| `sitescopeUITests/` | Flows through the real app on `Services/FakeSupabase` (Supabase in memory, Debug only, `-fakeServer`) |
| `supabase/tests/` | Access rules of the database (pgTAP) |
| `supabase/` | CLI config, schema migrations and seed data |

## Screen pattern (HIG)

Every list screen works the same: rows with icon, title and subtitle and a sync badge; "+" adds; Edit renames the item on screen; people are added in the People section; Delete is the last section, only while editing; rows offer retry through swipe and context menus; one name prompt for creating; deleting always asks with the item's name; empty lists show a `ContentUnavailableView` with the action; a Sync section shows what can't upload, only while something can't. Controls appear only if the caller's level allows them.

## Data model

`Project` → `House` → `Room` → drawings (`Drawing`). A room has a name, a description, a responsible person and a scan (`coordinate_id`, `map_path`, `scan_guide_jpeg`, `surfaces`). A drawing is geometry only: `line` (strokes), `area` or `image`, with `pose` and points in the room's coordinate system. No tasks, titles or priority; status belongs to the room (decided 2026-11-28).

## Persistence and sync

- Each account has `Application Support/sitescope/accounts/<user>/data.json` plus `assets/` (scans, photos). Writes are atomic and serialized; an unreadable file is moved aside, never deleted. The pre-account `sitescope/local.json` is left untouched.
- A change is written to the phone, then queued (`OutboxItem`, one per record). The queue uploads on reconnect, foreground, refresh and after each change: parents first, deletes children first, files right before the record that needs them.
- Writes name the server revision (`changes_count`) they are based on. On a mismatch the engine reads the row and merges per field against the last synced version: only one side changed → that side; both changed → `ConflictPolicy` (default `LastChangeWins`, the phone's upload). Deleted on the server but edited here → recreated. Deleted here but edited there → restored. A different scan on the server → the phone's scan and its drawings move to a new room. Every such case leaves a `SyncNotice`.
- A change the server refuses is marked failed with its reason and retried only when the user asks. Being offline just waits.
- Rights (`scope_level`) are cached per scope; something created on the phone and not yet uploaded belongs to its creator. Sharing and handing over need the network.

## Spatial contract

- Units: metres, ARKit right-handed gravity-aligned coordinates. `Pose` = column-major 4×4 rigid matrix (no scale/reflection/NaN).
- Each room has an immutable `coordinate_id`. A scan saves an `ARWorldMap` containing an anchor `sitescope.room.<coordinate_id>` at the room origin (**do not rename** — saved maps depend on it).
- Annotations store `roomFromAnnotation` + local vertices. Rendering: `sessionFromRoom × roomFromAnnotation`; placement uses `inverse(sessionFromRoom)`.
- Published maps are immutable. Remapping = new room.
- Recognition: notes are shown only after the room anchor is restored **and** tracking is normal for ≥ 2 s with mapping status mapped/extending. Tracking loss hides them. Never falls back to an arbitrary origin. 40 s timeout is a warning; search continues; explicit restart available.

## Scanning and drawing

- Scanning is guided in five steps (`ScanStage`): floor or ceiling, walls (75 % coverage), three positions, four view directions, and a connected map with enough feature points. The user moves on with Next (or Next Anyway). This is coaching, not a coverage guarantee.
- Optional saved-view photo (≤ 512 px JPEG, ≤ 64 KB) helps a human find the viewpoint; it is never used for matching.
- Drawing works on the live camera or on a **frozen view** (Freeze: camera snapshot + matrices). Touches land on the scanned surfaces, also on whole walls ARKit does not see as a plane right now; points off the surface are ignored. Strokes: ≤ 32 per drawing, ≤ 256 samples each, ≤ 2,048 total, Chaikin-smoothed tubes. Shapes (rectangle, circle, triangle) are saved as areas, level on walls. Photos: ≤ 2,048 px PNG, textured quads with physical size, upright and rotatable in quarter turns.
- A hit counts only on a surface settled for 0.6 s, 0.15–5 m away.
- Rendering is bounded: ≤ 24 surface outlines (12 when reduced), ≤ 32 image textures, reduced mode on memory/thermal pressure.

## Lifecycle

`.background` pauses AR; returning resumes without reset so ARKit relocalizes (scan in progress is kept). `.inactive` does not pause. Idle timer off while AR is open. Unsaved drafts are lost on force-quit. Map-save callbacks are generation-checked (`MapSaveTransaction`) so a reset session can never publish a stale map.

## Concurrency

`SWIFT_STRICT_CONCURRENCY = complete`, no warnings (as of 2026-10-31). Two documented `@unchecked Sendable` hand-offs (new world map, read-only camera buffer).

See [decisions/0001](decisions/0001-marker-free-shared-localization.md) for why ARWorldMap is used instead of markers or cloud anchors.
