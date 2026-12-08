# sitescope

Drawings that stay where the work is. You scan a room once with the iPhone camera, then draw lines and shapes and pin photos onto walls and surfaces, and describe the work in the room's description. Later a colleague opens the same room: when the phone recognizes it, every drawing appears in place. Away from the room, the same room opens as a 3D model.

Native iOS 17+ app (SwiftUI, ARKit, RealityKit) with a Supabase backend. LiDAR is not required, and there are no third-party iOS dependencies. DHBW TIF24A course project by Leonard Aichele and David Westhauser. Repository: <https://github.com/DavidWesthauser/sitescope>.

Contents: [Requirements and status](#requirements-and-status) · [Install and run](#install-and-run) · [Cloud backend](#cloud-backend) · [Automated tests](#automated-tests) · [Using the app](#using-the-app) · [AI usage](#ai-usage) · [Documentation](#documentation)

## Requirements and status

Snapshot of 2026-12-08. Details and evidence: [docs/STATUS.md](docs/STATUS.md). Requirement texts: [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md).

✅ done and verified · 🟡 partial, or implemented but not verified · ❌ missing

### Project MUST-HAVEs (agreed with the lecturer)

| ID | Requirement | State | What exists, what is missing |
|---|---|---|---|
| M1 | Create, edit, save and delete room notes, on the phone and on a server | 🟡 | Drawings, description, dimensions and status are created, changed and deleted on the phone and uploaded to the server. Not yet checked with two phones |
| M2 | Upload later what was made offline | 🟡 | Changes wait in a queue on the phone and upload when online, on returning to the app or on refresh; conflicts are merged per field. Tested with a fake server, not yet with two phones against the hosted project |
| M3 | Room notes as AR view on site and as 3D view | 🟡 | Guided scan, drawing in AR, AR walkthrough, 3D view without the camera. Used on an iPhone 12 mini; measurements and a LiDAR iPhone still open |
| M4 | Accounts and their files on a backend | 🟡 | Accounts, records, scans and images on the hosted Supabase project. Not yet checked across two phones |
| M5 | Roles with read, write and delete rights | 🟡 | Admin, responsible, member and external, granted per project, house or room and enforced by row-level security. Checked in the simulator; admin screens and automated database tests missing |
| M6 | Sign in with username and password | 🟡 | Email and password. Whether the login name stays the email is still open |
| M7 | Dark mode | 🟡 | System colors and own colors for light, dark and high contrast; Appearance setting System, Light or Dark. No full audit of the AR screens |
| M8 | Comments with image, audio and text on projects, houses and rooms | 🟡 | Comments with text, photo and voice message, replies, delete, admin hide. Online only; not yet tried by two people on phones |
| M9 | Navigable structure project → house → room | 🟡 | All three levels, synced with the server. Not yet checked with two phones |

### General MUST-HAVEs (course)

| ID | Requirement | State | What exists, what is missing |
|---|---|---|---|
| G1 | Mobile-first design, UI/UX | 🟡 | Native SwiftUI lists, forms and sheets following Apple's HIG. No VoiceOver audit |
| G2 | Cloud data storage | 🟡 | Records in Postgres, scans, images and voice messages in Supabase Storage |
| G3 | Accounts and server-side protection | 🟡 | Row-level security, column privileges and storage policies on the server. Checked by hand against the API; no automated database tests, no human review yet |
| G4 | Native device feature | 🟡 | Camera with ARKit in the main workflow, photo picker, microphone for voice messages; permission requests and denial messages. Not tested on a phone since the latest changes |
| G5 | Error handling and state | 🟡 | Input validation, readable server errors, offline status in the bottom bar, failed changes with retry, sync on return, AR interruption handling. Unsaved AR drafts are lost if the app is force-quit |
| G6 | Automated tests | 🟡 | Unit tests for the core logic and app tests with a fake server pass; 5 UI tests, which need a test account and were not run since the latest changes |
| G7 | Code quality and architecture | 🟡 | MVVM: views → `@Observable` view models → services behind protocols → pure logic in `Core/`. Formatted and linted with `swift-format`. Some files are still over 300 lines |
| — | Reproducible backend with seed data | ❌ | Only the later migrations are in `supabase/migrations/`; the base schema, seed data and examiner accounts are missing (T-029, H-007) |

### NICE-TO-HAVEs

| ID | Feature | State | What was built and where to find it |
|---|---|---|---|
| N1 | Language setting | 🟡 | English and German, including permission texts. **Settings → Language** switches the app at once, independent of the phone's language. Not yet checked by a human |
| N2 | LiDAR for precise 3D models | 🟡 | Partial: on LiDAR iPhones the scanned mesh shows while scanning and lines follow it. The mesh is not saved into the 3D view. Not tested on a Pro iPhone |
| N3 | Export (3D file, video) | 🟡 | Partial: in a room, **View in 3D → Export** shares a 3D model with photo textures (USDZ) or a mesh only (OBJ) through the share sheet. Video export is missing |
| N4 | Two-factor authentication | ❌ | Not built |
| — | Viewpoint photo for recognition | 🟡 | While scanning, **Scan options → Save a viewpoint photo**. When the room is reopened, the photo shows which view to look for. Not tested on a phone since the latest changes |

## Install and run

**Supported platform:** iPhone with iOS 17 or later (ARKit world tracking). LiDAR is optional. iPad and Mac are not supported. The simulator runs everything except the camera, AR and scanning.

**Tested on:**

- iPhone 17 simulator, iOS 27.2 (Xcode 27.2): all screens and the automated tests (2026-12-08)
- iPhone 18 Pro simulator: sign-in, projects, sharing and sync against the hosted backend (2026-11-27/28)
- iPhone 12 mini (no LiDAR): installed and used by the team for scanning and drawing; the latest AR changes were not tested on it

**Prerequisites:** a Mac with Xcode and Swift 6 tools (tested with Xcode 27.2), an Apple ID in Xcode, and a Supabase project (see [Cloud backend](#cloud-backend)). The iPhone needs Developer Mode turned on.

1. Clone the repository and open `sitescope.xcodeproj`.
2. Copy `sitescope/Resources/Secrets.example.xcconfig` to `sitescope/Resources/Secrets.xcconfig` and enter the Supabase URL and publishable key (see below). The file is ignored by Git.
3. In Xcode, sign in under **Settings → Accounts**. In the target's **Signing & Capabilities**, choose your team; with a free team, also choose a bundle ID of your own.
4. Connect the iPhone and trust the Mac, choose it as the run destination and press **Run**. Without a phone, choose a simulator.
5. Register or sign in. Without `Secrets.xcconfig` the app shows only the sign-in screen with a hint.

The Xcode project is generated: change `scripts/generate_project.py` and run `python3 scripts/generate_project.py`; do not edit `project.pbxproj` by hand.

## Cloud backend

Full guide: [docs/BACKEND_SETUP.md](docs/BACKEND_SETUP.md). Data model, rights and API: [docs/DATABASE_API.md](docs/DATABASE_API.md).

> **Not yet reproducible from the repository.** The base schema (tables, row-level security, server functions) was created in the SQL editor of the hosted project and is described in DATABASE_API.md, but it is not yet a migration in `supabase/migrations/`, and there is no seed data. Both are open in T-029 and H-007. Until then, a new instance has to be built from DATABASE_API.md.

**Own instance**

1. Create a Supabase project. Under **Authentication → Providers → Email**, turn on email and password; *Confirm email* may be off for testing.
2. Under **Authentication → URL Configuration**, add `sitescope://auth` to the redirect URLs, so confirmation and password-reset links open the app.
3. Create the schema from DATABASE_API.md, then run the migrations in `supabase/migrations/` in order (storage bucket and its policies, column grants, removal of organization leftovers, rules for comment files).
4. Make an admin in the SQL editor: `insert into public.admins (user_id) select id from auth.users where email = '…';`.
5. Put the project URL and the **publishable** key (`sb_publishable_…`) into `Secrets.xcconfig`:
   ```xcconfig
   SUPABASE_URL = https:/$()/<project-ref>.supabase.co
   SUPABASE_ANON_KEY = sb_publishable_…
   ```
   Keep `https:/$()/` as it is: in an xcconfig, `//` starts a comment. Never put the database password, a secret key or the service-role key into the app or into Git.

**Access rules:** every table has row-level security. Levels per project, house or room: admin, responsible, member, external, none; the highest applicable level wins, and grants are inherited downwards. Storage policies in the bucket use the same levels through `storage_can_read`, `storage_can_write` and `storage_can_delete`.

**Server-side functions (RPCs):** `grant_access` and `revoke_access` for sharing, `set_comment_hidden` for admins, `scope_level` and `project_level` for the caller's level, `is_admin` and `is_active_user`. There are no Edge Functions.

**Local stack:** `supabase start` runs a local stack from `supabase/config.jsonc`, but it has no schema until T-029. The app accepts only `https` URLs, so it cannot use the local stack directly.

## Automated tests

```sh
swift test
```

Runs the core logic tests (geometry, scanning, sync rules, access rules, models) on the Mac, without a simulator or a server.

```sh
xcodebuild -project sitescope.xcodeproj -scheme sitescope -destination 'platform=iOS Simulator,name=iPhone 17' -testLanguage en -testRegion US test
```

Runs the app tests (`sitescopeAppTests`: Supabase client, sync and services against a fake server, AR layout, 3D view, language) and the UI tests (`sitescopeUITests`). The localization tests expect English, so keep `-testLanguage en` when the simulator runs in another language. If there is no iPhone 17 simulator, use any other iPhone simulator.

The UI tests sign in against a real backend. Set a dedicated test account under **Product → Scheme → Edit Scheme → Test → Arguments → Environment Variables**: `sitescope_TEST_EMAIL` and `sitescope_TEST_PASSWORD`. Without it, `testAppRequiresSignIn` still runs and the others are skipped. The flows covered:

- Sign-in is required (error case)
- Create, rename and delete a project, house and room
- Share a project
- Edit mode on the project screen
- Images shown outside edit mode

There are no automated database tests (pgTAP) yet (T-029). Before committing, format and lint:

```sh
swift format --in-place --recursive sitescope sitescopeTests sitescopeAppTests sitescopeUITests Package.swift
```

```sh
swift format lint --strict --recursive sitescope sitescopeTests sitescopeAppTests sitescopeUITests Package.swift
```

## Using the app

1. **Account.** Register or sign in; the app is only usable with an account.
2. **Structure.** Create a project with **+** (you become responsible for it), add houses, then rooms.
3. **Scanning.** In a room, tap **Scan Room**. The scan coach leads step by step: floor or ceiling, the walls, then a few spots and viewing directions. Pause about a second at each textured view, and point at furniture or door frames, not at blank walls. Tap **Finish** when the room is ready. **Scan options** shows the progress and can save a viewpoint photo.
4. **Drawing.** **Draw in AR** first recognizes the room: look at the same details as during the scan, with the saved viewpoint photo as a guide. Once it is recognized, draw lines, shapes (rectangle, circle or triangle) or photos on a surface. **… → Placement Settings** sets a fixed distance. **Done** saves and goes back.
5. **Looking at a room.** **View in AR** shows the drawings in the real room. **View in 3D** shows the room as a model anywhere; **Export** shares it as USDZ or OBJ.
6. **Comments.** Projects, houses and rooms have comments with text, a photo or a voice message, and replies. They need a network connection.
7. **Sharing.** Under **… → People** on a project, house or room, add people as *member* (adds rooms, scans, draws) or *external* (views only). Access on a project or house covers everything inside it.
8. **Offline.** Rooms work offline. The bottom bar shows changes that wait or could not upload; swipe such a row to the right, or use **Retry Upload** in its menu, to send it again. **Settings** lists all failed changes.
9. **Administration.** Admins manage people under **Settings → Administration**. **Settings → Language** switches between English and German for this app only.

## AI usage

Full record: [docs/AI_USAGE.md](docs/AI_USAGE.md).

**Tools:** OpenAI Codex until 2026-10-31, for large parts of the Swift, SwiftUI and ARKit code, Supabase migrations, tests and docs. Claude Code from 2026-10-31, for reviews (performance, app lifecycle, MVVM), refactoring, documentation and ticket planning.

**How we checked generated code:** compiling with strict concurrency, deterministic unit tests, UI tests, screenshots and code review. These checks do not prove AR on a real phone or the live backend; those need the manual tests in [docs/DEVICE_TESTING.md](docs/DEVICE_TESTING.md).

**Examples of generated code we corrected or rejected:**

- Concurrent snapshot requests while drawing on a locked view: a late callback could clear a valid drawing plane. Fixed so stale and duplicate requests are rejected, with an ordering test.
- A layout for the AR tools card with `ViewThatFits` would have reset its state and flickered, and a test called a helper that did not exist. Rejected before committing; the view was split instead and the test rewritten against the real API.
- The scan miniature was invisible until its animation clock advanced, while the layout tests still passed. It now draws existing geometry at once, with a pixel test.

The commits of the first examples are from before the history was squashed on 2026-11-05 and are not in this repository.

**Personal reflections:** still to be written by each team member (H-006), with one example per person that they checked, corrected or rejected, and its commit.

- Leonard Aichele: *open*
- David Westhauser: *open*

## Documentation

| | |
|---|---|
| [docs/README.md](docs/README.md) | Docs index |
| [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) | Requirements and grading |
| [docs/STATUS.md](docs/STATUS.md) | What is done and what is missing |
| [docs/tickets/](docs/tickets/) | Work items |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Code structure (MVVM layers) and spatial contract |
| [docs/CONVENTIONS.md](docs/CONVENTIONS.md) | Code style, naming, formatter and linter |
| [docs/BACKEND_SETUP.md](docs/BACKEND_SETUP.md) | Supabase setup and app configuration |
| [docs/DATABASE_API.md](docs/DATABASE_API.md) | Database model, rights and API |
| [docs/DEVICE_TESTING.md](docs/DEVICE_TESTING.md) | Manual iPhone tests |
| [docs/AI_USAGE.md](docs/AI_USAGE.md) | AI usage and corrections |
