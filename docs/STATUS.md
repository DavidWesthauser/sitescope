# Project status

Snapshot: **2026-12-02**. Requirement IDs refer to [REQUIREMENTS.md](REQUIREMENTS.md); ticket IDs to [tickets/](tickets/).

## Summary

- Sign-in is required. Projects and houses are changed online; rooms (description, dimensions, status, scan, drawings) work offline and sync in the background with `changes_count` and per-field merge (T-008). Rights per project, house or room follow DATABASE_API.md (T-003, T-006).
- A room's scan data and drawings are one JSON file per change in the storage-bucket; there is no drawings table (T-029). Drawings carry no text and there are no tasks (decided 2026-11-28).
- Text comments with replies on project, house and room, online only (T-011). Photos and voice messages are dropped (team decision 2026-12-02; H-002 agrees it with the lecturer).
- The bucket migration is written but not reviewed or run on the hosted project, so rooms, scans and drawings stay on the phone marked "couldn't upload" (T-029).
- Everything is named `sitescope` (T-001).
- `.gitignore` ignores `**/Secrets.xcconfig` and build artifacts; no secret was ever committed (history checked 2026-11-19, T-002).
- The hosted project runs the design from DATABASE_API.md (created in the SQL editor on 2026-11-26). The design itself is not in `supabase/migrations/` (only the bucket and grants migrations are) and there are no pgTAP tests yet (T-029).
- Missing entirely: app icon, seed data and examiner accounts, language setting, LiDAR mode, 3D/video export, 2FA.
- History was squashed into one `init` commit on 2026-11-05; regular small commits by both members from now on (P2, H-004).

## Ticket order

T-029 → H-003 → T-010 readout → H-001 → rest of T-010 → T-027 → T-011 → T-006 → T-003 → T-008 → T-015 → H-005 → H-006 → H-007. Any time: H-002, H-004, T-012, T-028. T-021 only if time remains.

## Requirement status

Legend: ✅ done and verified · 🟡 partial / implemented but unverified · ❌ missing

| ID | Requirement | State | What exists / what's missing | Tickets |
|---|---|---|---|---|
| M1 | CRUD room notes, local + server | 🟡 | Drawings, description, dimensions and status are created, changed and deleted on the phone and queued; uploading needs the bucket on the hosted project | T-029, T-008 |
| M2 | Upload later after offline creation | 🟡 | Persistent queue, upload on reconnect/foreground/refresh, conflicts by revision; covered by `SyncTests` with a fake server. Not yet possible against the hosted project (T-029) | T-008 |
| M3 | AR view on site + 3D view elsewhere | 🟡 | Scanning, drawing and the AR walkthrough save on the phone; uploading scans needs T-029. Debug developer panel exists. 3D view of the saved surfaces and drawings without the camera (T-009), unit and layout tests, not yet looked at by a human. AR physically unverified | T-029, T-009, T-010, H-001 |
| M4 | Accounts and their files on backend | 🟡 | Accounts and records on the hosted project; bucket migration written, not run there yet | T-029, H-003 |
| M5 | Roles with read/write/delete rights | 🟡 | Levels admin / responsible / member / external from DATABASE_API.md, granted per project, house or room; screens show controls by level, checked in the simulator for member, external and a single-room grant (2026-11-27). Admin screens unchecked (no admin), not reviewed by a human, no pgTAP in the repo | T-006, T-029 |
| M6 | Login with username + password | 🟡 | Email/password sign-in required; sign-in, wrong-password error and sign-out checked in the simulator against the hosted project (2026-11-27). Login name decision open (H-002) | T-003 |
| M7 | Dark mode | 🟡 | System colors plus asset-catalog `AccentColor`/`Warning` (light, dark, high contrast, ≥ 4.5:1); Appearance setting System/Light/Dark in Settings (its UI test was removed with on-device mode). Fixed white/black only in AR overlays. Simulator screenshots 2026-11-26 readable in both modes; no app icon, no full audit of AR screens | T-012 |
| M8 | Comments (image, audio, text) on project/house/room | 🟡 | Text comments with replies, delete and admin hide on all three levels, online only. Image and audio dropped by the team (lecturer not asked yet, H-002) | T-011, H-002 |
| M9 | Project → House → Room | 🟡 | All three levels; projects and houses on the server, rooms upload once the bucket runs there (T-005 done) | T-029 |
| N1 | Language setting | ❌ | UI strings are English literals, no String Catalog | T-021 |
| N2 | LiDAR 3D models | ❌ | Camera-only plane detection; no RoomPlan/scene reconstruction | T-021 |
| N3 | Export 3D file / video | ❌ | Not implemented (the project transfer file was removed) | T-021 |
| N4 | 2FA | ❌ | Not implemented | T-021 |
| G1 | Mobile-first UI, HIG, accessibility | 🟡 | Native SwiftUI lists/forms/sheets; HIG pass on Project, House, Room, Settings (renamable inline title, Share in the navigation bar, image header, inline sync problems, destructive actions in own section with named confirmation, footers). New project, house, room, access and administration screens follow the same patterns. No VoiceOver audit; the screenshot tour was removed with on-device mode | T-012 |
| G2 | Cloud storage | 🟡 | Records on the hosted project; files and AR data need the bucket (T-029) | T-003, T-029 |
| G3 | Accounts + server-side protection | 🟡 | RLS, guards and column privileges of the design run on the hosted project; checked by hand against the API on a local copy (2026-11-27). No pgTAP in the repo, not reviewed by a human | T-003, T-006, T-029 |
| G4 | Native device feature | 🟡 | Camera + ARKit in the core workflow; permission request and denial message. Not verified on a phone since the latest changes. PhotosPicker for images | H-001 |
| G5 | Error handling / lifecycle | 🟡 | Validation, readable server errors, no blocking errors offline (status in the bottom bar, failed badge with retry), sync on foreground, AR interruption handling | T-008, T-012 |
| G6 | Automated tests | 🟡 | `swift test`: 87 core tests pass (2026-12-02). `SyncTests`, `BackendTests` and the UI tests exist but were not run on the simulator after T-008; the hierarchy UI test needs a test account | T-015 |
| G7 | Architecture / code quality | 🟡 | Folders App/Core/AR/Services/Views. Code is formatted with `swift-format` (`.swift-format`, see `docs/CONVENTIONS.md`) and lint-clean. Model (Core) → services → view model (`Store`) → views; no deprecated APIs; compiles without warnings (2026-11-28) | T-008, T-027 |
| — | Reproducible backend + seed data | ❌ | The design exists only on the hosted project; migration, seed and examiner accounts missing | T-029, T-015, H-007 |
| P2 | Regular commits by both members | 🟡 | History squashed into one `init` commit on 2026-11-05; work since then goes through branches and PRs. Both members still need regular commits | H-004 |
| P4 | AI reflection per member in README | 🟡 | Tool usage documented in AI_USAGE.md; personal examples per member missing | H-006 |

## What is implemented (code map)

See ARCHITECTURE.md for the layers. In short: screens in `sitescope/Views/` (`ProjectListView`, `ProjectView`, `HouseView`, `RoomView`, `AccessViews`, `SyncViews`, `SettingsView`, `ARScreen`), the view model `sitescope/App/Store.swift`, storage and sync in `sitescope/Services/` (`LocalDataStore`, `LocalRepository`, `SyncEngine`, `RemoteStore`), rules in `sitescope/Core/` (`Models`, `Access`, `Sync`, spatial math). Tests: `sitescopeTests` (core), `sitescopeAppTests` (backend, sync with a fake server, AR layout), `sitescopeUITests/WorkflowTests.swift`.

## Known issues

- Legacy marker/reference-point fields and the `marker`, `text`, `arrow` drawing kinds remain in the models (inactive; deleted in T-027).
- Without `Secrets.xcconfig` the app shows only the sign-in screen with a hint.
- Projects saved on phones in the old on-device mode stay in `local.json` but are no longer shown.
- In the design, creating a project accepts any `responsible_id` (T-029).
- Deleting a room, house or project leaves its files on the phone and in the bucket (T-027).
- Force-quitting the app loses unsaved AR drafts.
- Long-scan crash on iPhone 12 mini reported earlier; mitigations added, never confirmed on device (H-001).
- The AR core is unproven on phones: accuracy, moved furniture and sharing between phones (H-001). A room map cannot be replaced, so a changed room means a new room without its notes (T-010).
- Bugs found by reading the code, including files left behind after deletes, are listed in T-027.

## Last verification

- 2026-12-02 (ticket review, branch `docs/ticket-refresh`): every ticket checked against the code; `swift test` passes (87 tests). No simulator run.
- 2026-11-28 (T-008, branch `T-003-cloud-accounts`):
  - Lint clean; `swift test` passes; app and tests compile without warnings; no deprecated APIs.
  - Simulator (iPhone 18 Pro) against the hosted project, test account as owner: sign-in; create project and house (uploaded); room saved on the phone and shown as "couldn't upload" with a readable reason (the server lacks the T-029 columns); description saved on the phone; rename; context menus, swipe to retry, Settings list of failed changes; people screen; delete alerts with Cancel; one-tap "…" menus; sign-out warning about waiting changes. Test projects removed from the server afterwards.
  - Not checked yet: offline mode in the simulator, conflict handling against a real server (needs T-029), AR on a phone.
- 2026-11-27 (T-003): rights as owner, member, external and room-only grant checked in the simulator.
- Physical device: last install was commit `88d4de7` (pre-squash, not in this repo) on iPhone 12 mini (2026-10-23); latest AR changes not tested on hardware.
