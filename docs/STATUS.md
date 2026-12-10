# Project status

Snapshot: **2026-12-08**. Requirement IDs refer to [REQUIREMENTS.md](REQUIREMENTS.md); ticket IDs to [tickets/](tickets/).

## Summary

- Sign-in is required. Projects and houses are changed online; rooms (description, dimensions, status, scan, drawings) work offline and sync in the background with `changes_count` and per-field merge (T-008). Rights per project, house or room follow DATABASE_API.md (T-003, T-006).
- A room's scan data and drawings are one JSON file per change in the storage-bucket; there is no drawings table (T-029). Drawings carry no text and there are no tasks (decided 2026-11-28).
- Comments with replies, photos and voice messages on project, house and room, online only (T-011).
- The bucket and its policies exist on the hosted project. On 2026-12-08 the update grants, the removal of the organization leftovers and the comment-file rules were run there (T-029); creating projects, sharing and saving scans failed before. A human review of the migrations is still open.
- Scanning is guided step by step and the user moves on themselves (T-028); drawing uses one Markup-style toolbar with shapes and upright, rotatable photos (T-010). The 3D view shows a cleaned-up room and exports USDZ or OBJ (T-009). The app is in English and German with an in-app language switch (T-021).
- Everything is named `sitescope` (T-001).
- `.gitignore` ignores `**/Secrets.xcconfig` and build artifacts; no secret was ever committed (history checked 2026-11-19, T-002).
- The hosted project runs the design from DATABASE_API.md (created in the SQL editor on 2026-11-26); organizations were dropped since, and DATABASE_API.md still mentions them. Since 2026-12-08 the design is in `supabase/migrations/` (read from the hosted project) and `supabase/seed.sql` has test data with one account per level; both run locally with `supabase db reset`. The access rules are tested in `supabase/tests/` (pgTAP).
- Missing entirely: app icon, examiner accounts on the hosted project, video export, 2FA.
- History was squashed into one `init` commit on 2026-11-05; regular small commits by both members from now on (P2, H-004).

## Ticket order

T-029 → H-003 → T-010 readout → H-001 → rest of T-010 → T-027 → T-011 → T-006 → T-003 → T-008 → T-015 → H-005 → H-006 → H-007. Any time: H-002, H-004, T-012. T-021 only if time remains.

## Requirement status

Legend: ✅ done and verified · 🟡 partial / implemented but unverified · ❌ missing

| ID | Requirement | State | What exists / what's missing | Tickets |
|---|---|---|---|---|
| M1 | CRUD room notes, local + server | ✅ | Drawings, description, dimensions and status are created, changed and deleted on the phone and queued; drawings are also deleted from the room screen. | T-008, H-003 |
| M2 | Upload later after offline creation | ✅ | Persistent queue, upload on reconnect/foreground/refresh, conflicts by revision; covered by `SyncTests` with a fake server and a UI test that quits the app while a room waits | T-008, H-003 |
| M3 | AR view on site + 3D view elsewhere | 🟡 | Guided scan in five steps (T-028), drawing with lines, shapes and photos, AR walkthrough. 3D view of the cleaned-up room without the camera, with USDZ/OBJ export (T-009 done). Tested by the team on two iPhones, a Pro with LiDAR and a normal one without; the H-001 measurements are still open | T-010, H-001, H-005 |
| M4 | Accounts and their files on backend | ✅ | Accounts, records and files on the hosted project (bucket and grants there since 2026-12-08) | T-029, H-003 |
| M5 | Roles with read/write/delete rights | 🟡 | Levels admin / responsible / member / external from DATABASE_API.md, granted per project, house or room; screens show controls by level, checked in the simulator for member, external and a single-room grant (2026-11-27). Enforced by the database, tested in `supabase/tests/`. Not reviewed by a human | T-006, T-029 |
| M6 | Login with username + password | 🟡 | Email/password sign-in required; sign-in, wrong-password error and sign-out checked in the simulator against the hosted project (2026-11-27). Login name decision open (H-002) | T-003 |
| M7 | Dark mode | 🟡 | System colors plus asset-catalog `AccentColor`/`Warning` (light, dark, high contrast, ≥ 4.5:1); Appearance setting System/Light/Dark in Settings (its UI test was removed with on-device mode). Fixed white/black only in AR overlays. Simulator screenshots 2026-11-26 readable in both modes; no app icon, no full audit of AR screens | T-012 |
| M8 | Comments (image, audio, text) on project/house/room | ✅ | YouTube-style comments with text, photo and voice message, replies, delete and admin hide on all three levels, online only. Voice messages tried against the hosted project | T-011, H-005 |
| M9 | Project → House → Room | 🟡 | All three levels; projects and houses on the server, rooms upload once the bucket runs there (T-005 done) | T-029 |
| N1 | Language setting | ✅ | English and German (String Catalog, permission texts); Settings > Language switches at once. | T-021 |
| N2 | LiDAR 3D models | 🟡 | On iPhones with LiDAR, ARKit uses the sensor by itself to find walls, floor and ceiling; the 3D model is built from these. The LiDAR mesh is not used (removed 2026-12-10: never saved, and in the way of drawing) | T-021 |
| N3 | Export 3D file / video | 🟡 | USDZ (photos as textures) and OBJ from the 3D view; video missing | T-009, T-021 |
| N4 | 2FA | ❌ | Not implemented | T-021 |
| G1 | Mobile-first UI, HIG, accessibility | 🟡 | Native SwiftUI lists/forms/sheets; HIG pass on Project, House, Room, Settings (renamable inline title, Share in the navigation bar, image header, inline sync problems, destructive actions in own section with named confirmation, footers). New project, house, room, access and administration screens follow the same patterns. No VoiceOver audit; the screenshot tour was removed with on-device mode | T-012 |
| G2 | Cloud storage | 🟡 | Records on the hosted project; files and AR data need the bucket (T-029) | T-003, T-029 |
| G3 | Accounts + server-side protection | 🟡 | RLS, guards and column privileges of the design run on the hosted project; checked by hand against the API on a local copy (2026-11-27). Tested in `supabase/tests/`. Not reviewed by a human | T-003, T-006, T-029 |
| G4 | Native device feature | ✅ | Camera + ARKit in the core workflow; permission request and denial message. Tested on two iPhones. PhotosPicker for images | H-001 |
| G5 | Error handling / lifecycle | 🟡 | Validation, readable server errors, no blocking errors offline (status in the bottom bar, failed badge with retry), sync on foreground, AR interruption handling | T-008, T-012 |
| G6 | Automated tests | ✅ | Unit, integration (`FakeSupabase`, Supabase in memory), UI (6 flows, 3 error cases) and database tests (pgTAP, `supabase/tests/`); none needs an account or the hosted project. README lists them | T-015 |
| G7 | Architecture / code quality | 🟡 | Folders App/Core/AR/Services/Views. Code is formatted with `swift-format` (`.swift-format`, see `docs/CONVENTIONS.md`) and lint-clean. Model (Core) → services → view models (`@Observable`: `AppViewModel`, `ARViewModel`, `Room3DViewModel`, voice) → views; MVVM review fixes 2026-12-08 (T-027); no deprecated APIs | T-008, T-027 |
| — | Reproducible backend + seed data | 🟡 | Schema and seed in `supabase/`; `supabase db reset` runs them locally and the seed accounts see what their level allows (2026-12-08). Not reviewed by a human, not tried on a new hosted project, no examiner accounts | T-029, T-015, H-007 |
| P2 | Regular commits by both members | 🟡 | History squashed into one `init` commit on 2026-11-05; work since then goes through branches and PRs. Both members still need regular commits | H-004 |
| P4 | AI reflection per member in README | 🟡 | Tool usage documented in AI_USAGE.md; personal examples per member missing | H-006 |

## What is implemented (code map)

See ARCHITECTURE.md for the layers. In short: screens in `sitescope/Views/` (`ProjectListView`, `ProjectView`, `HouseView`, `RoomView`, `AccessViews`, `SyncViews`, `SettingsView`, `ARScreen`), the view models in `sitescope/App/` (`AppViewModel` with `AppViewModel+Records`, `AppViewModel+Sharing`, `AppViewModel+Sync`; `Room3DViewModel`; `VoiceMessages`), storage and sync in `sitescope/Services/` (`LocalDataStore`, `LocalRepository`, `SyncService`, `SupabaseService`, `ImageService`, `CommentService`), rules in `sitescope/Core/` (`Models`, `Access`, `Sync`, spatial math). Tests: `sitescopeTests` (core), `sitescopeAppTests` (backend, sync with a fake server, AR layout), `sitescopeUITests` (flows), `supabase/tests` (database rules).

## Known issues

- The `marker`, `text` and `arrow` drawing kinds remain in the models (inactive, T-027): drawings of these kinds may still be on phones.
- Without `Secrets.xcconfig` the app shows only the sign-in screen with a hint.
- Projects saved on phones in the old on-device mode stay in `local.json` but are no longer shown.
- In the design, creating a project accepts any `responsible_id` (T-029).
- Deleting a room, house or project leaves its files on the phone and in the bucket (T-027).
- Force-quitting the app loses unsaved AR drafts.
- Long-scan crash on iPhone 12 mini reported earlier; mitigations added (H-001).
- AR works on both test iPhones (a Pro and a normal one), but accuracy is not measured yet (H-001). A room map cannot be replaced, so a changed room means a new room without its notes (T-010).
- Bugs found by reading the code, including files left behind after deletes, are listed in T-027.

## Last verification

- 2026-12-10 (branch `T-015-test-cleanup`): dead code removed, storage access moved from `ARScreen` and `Room3DView` into their view models, UI tests on a server in memory, database tests. Lint clean, all automated tests pass. **To check on an iPhone,** because the simulator has no AR: save a scan and go on drawing; save a line, a shape and a photo; reposition and delete a drawing; close with an unsaved drawing (must ask first); 3D view with photos, As Scanned and export.
- 2026-12-10 (before that change): the team reports the app tested on two iPhones, a Pro with LiDAR and a normal one, and voice messages working against the hosted project.
- 2026-12-08 (MVVM review, branch `T-009-3d-view`): lint clean; `swift test` passes; simulator tests on iPhone 17 with `-testLanguage en`: 186 pass, 1 skipped; UI tests skipped without a test account.
- 2026-12-02 (ticket review, branch `docs/ticket-refresh`): every ticket checked against the code; `swift test` passes (87 tests). No simulator run.
- 2026-11-28 (T-008, branch `T-003-cloud-accounts`):
  - Lint clean; `swift test` passes; app and tests compile without warnings; no deprecated APIs.
  - Simulator (iPhone 18 Pro) against the hosted project, test account as owner: sign-in; create project and house (uploaded); room saved on the phone and shown as "couldn't upload" with a readable reason (the server lacks the T-029 columns); description saved on the phone; rename; context menus, swipe to retry, Settings list of failed changes; people screen; delete alerts with Cancel; one-tap "…" menus; sign-out warning about waiting changes. Test projects removed from the server afterwards.
  - Not checked yet: offline mode in the simulator, conflict handling against a real server (needs T-029), AR on a phone.
- 2026-11-27 (T-003): rights as owner, member, external and room-only grant checked in the simulator.
