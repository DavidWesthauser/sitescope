# Project status

Snapshot: **2026-12-20** (submission). Requirement IDs refer to [REQUIREMENTS.md](REQUIREMENTS.md); ticket IDs to [tickets/](tickets/).

## Summary

- Sign-in is required. Projects and houses are changed online; rooms (description, dimensions, status, scan, drawings) work offline and sync in the background with `changes_count` and per-field merge (T-008). Rights per project, house or room follow DATABASE_API.md (T-003, T-006).
- A room's scan data and drawings are one JSON file per change in the storage-bucket; there is no drawings table (T-029). Drawings carry no text and there are no tasks (decided 2026-11-28).
- Comments with replies, photos and voice messages on project, house and room, online only (T-011).
- The bucket and its policies exist on the hosted project. On 2026-12-08 the update grants, the removal of the organization leftovers and the comment-file rules were run there (T-029). The migrations were reviewed by the team.
- Scanning is guided step by step and the user moves on themselves (T-028); drawing uses one Markup-style toolbar with shapes and upright, rotatable photos (T-010). The 3D view shows a cleaned-up room and exports USDZ or OBJ (T-009). The app is in English and German with an in-app language switch; on LiDAR iPhones the scan uses the sensor (T-021).
- Everything is named `sitescope` (T-001).
- `.gitignore` ignores `**/Secrets.xcconfig` and build artifacts; no secret was ever committed (history checked 2026-11-19, T-002).
- The hosted project runs the design from DATABASE_API.md (created in the SQL editor on 2026-11-26); organizations were dropped since. Since 2026-12-08 the design is in `supabase/migrations/` (read from the hosted project) and `supabase/seed.sql` has test data with one account per level; both run locally with `supabase db reset`. The access rules are tested in `supabase/tests/` (pgTAP).
- Not built: video export, 2FA, live progress (T-021).
- History was squashed into one `init` commit on 2026-11-05; since then both members commit through branches and PRs (P2, H-004).

## Tickets

All tickets are closed and in [tickets/done/](tickets/done/), each with what was built and what was decided not to do (2026-12-20).

## Requirement status

Legend: ✅ done · 🟡 partial · ❌ not built

| ID | Requirement | State | What exists / what's missing | Tickets |
|---|---|---|---|---|
| M1 | CRUD room notes, local + server | ✅ | Drawings, description, dimensions and status are created, changed and deleted on the phone and queued; drawings are also deleted from the room screen. | T-008, H-003 |
| M2 | Upload later after offline creation | ✅ | Persistent queue, upload on reconnect/foreground/refresh, conflicts by revision; covered by `SyncTests` with a fake server and a UI test that quits the app while a room waits | T-008, H-003 |
| M3 | AR view on site + 3D view elsewhere | ✅ | Guided scan (T-028), drawing with lines, shapes and photos, AR walkthrough, 3D view of the cleaned-up room with USDZ/OBJ export (T-009). Tested by the team on two iPhones, a Pro with LiDAR and one without. A changed room is scanned as a new room (no "Update scan") | T-010, T-028, H-001, H-005 |
| M4 | Accounts and their files on backend | ✅ | Accounts, records and files on the hosted project (bucket and grants there since 2026-12-08) | T-029, H-003 |
| M5 | Roles with read/write/delete rights | ✅ | Levels admin / responsible / member / external from DATABASE_API.md, granted per project, house or room; screens show controls by level. Enforced by the database, tested in `supabase/tests/`, reviewed by the team. A role change asks for the person's email | T-006, T-029 |
| M6 | Login with username + password | ✅ | Email (as the login name) and password; register, sign out, password reset with a link into the app | T-003 |
| M7 | Dark mode | ✅ | System colors plus asset-catalog `AccentColor`/`Warning` (light, dark, high contrast, ≥ 4.5:1); Appearance setting System/Light/Dark in Settings. Fixed white/black only in AR overlays | T-012 |
| M8 | Comments (image, audio, text) on project/house/room | ✅ | YouTube-style comments with text, photo and voice message, replies, delete and admin hide on all three levels, online only. Voice messages tried against the hosted project | T-011, H-005 |
| M9 | Project → House → Room | ✅ | All three levels, synced with the hosted project | T-005, T-029 |
| N1 | Language setting | ✅ | English and German (String Catalog, permission texts); Settings > Language switches at once. | T-021 |
| N2 | LiDAR support while scanning | ✅ | On iPhones with LiDAR, ARKit uses the sensor while scanning to find walls, floor and ceiling; the 3D model is built from these. Camera-only iPhones still work. The raw LiDAR mesh is not saved (removed 2026-12-10) | T-021 |
| N3 | Export 3D file / video | ✅ / ❌ | 3D file: USDZ (photos as textures) and OBJ from the 3D view ✅. Video export not built ❌ | T-009, T-021 |
| N4 | 2FA | ❌ | Not implemented | T-021 |
| G1 | Mobile-first UI, HIG, accessibility | ✅ | Native SwiftUI lists/forms/sheets; HIG pass on Project, House, Room, Settings (renamable inline title, Share in the navigation bar, image header, inline sync problems, destructive actions in own section with named confirmation, footers); app icon. No VoiceOver, Dynamic Type or 44 pt audit | T-012 |
| G2 | Cloud storage | ✅ | Records in Postgres; scans, images and voice messages in the storage-bucket on the hosted project | T-003, T-029 |
| G3 | Accounts + server-side protection | ✅ | RLS, guards, column privileges and storage policies on the hosted project; tested in `supabase/tests/`, checked by hand against the API and reviewed by the team | T-003, T-006, T-029 |
| G4 | Native device feature | ✅ | Camera + ARKit in the core workflow; permission request and denial message. Tested on two iPhones. PhotosPicker for images | H-001 |
| G5 | Error handling / lifecycle | ✅ | Validation, readable server errors, no blocking errors offline (status in the bottom bar, failed badge with retry), sync on foreground, AR interruption handling. Force-quitting loses unsaved AR drafts; unsaved description or comment text does not survive the background | T-008, T-012 |
| G6 | Automated tests | ✅ | Unit, integration (`FakeSupabase`, Supabase in memory), UI (6 flows, 3 error cases) and database tests (pgTAP, `supabase/tests/`); none needs an account or the hosted project. README lists them | T-015 |
| G7 | Architecture / code quality | ✅ | Model (Core) → services → view models (`@Observable`: `AppViewModel`, `ARViewModel`, `Room3DViewModel`, voice) → views; no view reaches the storage. Formatted with `swift-format` and lint-clean; no deprecated APIs. Some files stay over ~300 lines | T-008, T-014, T-027 |
| — | Reproducible backend + seed data | ✅ | Schema and seed in `supabase/`; `supabase db reset` runs them locally and the seed accounts see what their level allows. Examiner accounts for the hosted project are handed over in Moodle | T-029, T-015 |
| P2 | Regular commits by both members | ✅ | History squashed into one `init` commit on 2026-11-05; since then both members commit through branches and PRs | H-004 |
| P4 | AI reflection per member in README | ✅ | Tool usage in README and AI_USAGE.md; one reflection per member with examples and commits in the README | H-006 |

## What is implemented (code map)

See ARCHITECTURE.md for the layers. In short: screens in `sitescope/Views/` (`ProjectListView`, `ProjectView`, `HouseView`, `RoomView`, `AccessViews`, `SyncViews`, `SettingsView`, `ARScreen`), the view models in `sitescope/App/` (`AppViewModel` with `AppViewModel+Records`, `AppViewModel+Sharing`, `AppViewModel+Sync`; `Room3DViewModel`; `VoiceMessages`), storage and sync in `sitescope/Services/` (`LocalDataStore`, `LocalRepository`, `SyncService`, `SupabaseService`, `ImageService`, `CommentService`), rules in `sitescope/Core/` (`Models`, `Access`, `Sync`, spatial math). Tests: `sitescopeTests` (core), `sitescopeAppTests` (backend, sync with a fake server, AR layout), `sitescopeUITests` (flows), `supabase/tests` (database rules).

## Known issues

- Deleting a room, house or project leaves its files on the phone (`assets/`) and in the storage-bucket (T-027).
- Replies deleted together with their parent comment leave their files in the bucket (T-011).
- A sign-up reply the app can't read shows "check your email" (`SupabaseClient.authenticate`, T-027).
- The 100 MB download limit is checked only after the whole file was downloaded (`SupabaseClient.download`, T-027).
- Some AR texts are outdated: the scan-photo hint mentions the removed project export, others say "tasks", "image instructions" or "manager" (T-027).
- On the sign-in screen "Sign In" and "Create Account" stay English when the app runs in German, although the translations exist (T-027).
- `testDeletingADrawingRemovesItFromTheScreenAndThePhone` fails: its test room has no scan, and drawings are only saved in scanned rooms. With a scan in the test data it passes (T-027).
- Two AR error messages (room map or saved image can't be loaded) are only in English (T-027).
- Creating a project accepts any `responsible_id`; no guard that only an admin may create a project for someone else (T-029).
- The `marker`, `text` and `arrow` drawing kinds remain in the models (inactive), so older local files stay readable (T-027).
- A changed room cannot get an updated scan; it is scanned as a new room without its drawings (T-010).
- A role change asks for the person's email, because `grant_access` works by email (T-006).
- Force-quitting the app loses unsaved AR drafts.
- Without `Secrets.xcconfig` the app shows only the sign-in screen with a hint.
- Projects saved on phones in the old on-device mode stay in `local.json` but are no longer shown.

## Last verification

- 2026-12-20: tickets closed and docs updated for the submission. No code change since 2026-12-10. `swift test`: 106 pass. Database tests: 26 pass. App tests in the simulator (iPhone 17, iOS 27.0): 172 of 173 pass, see Known issues. UI tests not run. The team tested the app on two iPhones (a Pro with LiDAR and one without) and reviewed the access rules.
- 2026-12-10 (branch `T-015-test-cleanup`): dead code removed, storage access moved from `ARScreen` and `Room3DView` into their view models, UI tests on a server in memory, database tests. Lint clean, all automated tests pass.
- 2026-12-10 (before that change): the team reports the app tested on two iPhones, a Pro with LiDAR and a normal one, and voice messages working against the hosted project.
- 2026-12-08 (MVVM review, branch `T-009-3d-view`): lint clean; `swift test` passes; simulator tests on iPhone 17 with `-testLanguage en`: 186 pass, 1 skipped; UI tests skipped without a test account.
- 2026-12-02 (ticket review, branch `docs/ticket-refresh`): every ticket checked against the code; `swift test` passes (87 tests). No simulator run.
- 2026-11-28 (T-008, branch `T-003-cloud-accounts`):
  - Lint clean; `swift test` passes; app and tests compile without warnings; no deprecated APIs.
  - Simulator (iPhone 18 Pro) against the hosted project, test account as owner: sign-in; create project and house (uploaded); room saved on the phone and shown as "couldn't upload" with a readable reason (the server lacks the T-029 columns); description saved on the phone; rename; context menus, swipe to retry, Settings list of failed changes; people screen; delete alerts with Cancel; one-tap "…" menus; sign-out warning about waiting changes. Test projects removed from the server afterwards.
- 2026-11-27 (T-003): rights as owner, member, external and room-only grant checked in the simulator.
