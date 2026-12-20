# AI usage and handover preparation

Course rule: AI tools are allowed, but every member must understand, review and be able to explain the code; the README must contain a short reflection and **one concrete example per member** (see REQUIREMENTS.md P3–P5, ticket H-006).

## Tools

- **OpenAI Codex** (until 2026-10-31): large parts of the Swift/SwiftUI/ARKit implementation, Supabase migrations, tests and docs.
- **Claude Code** (from 2026-10-31), used by both members:
  - Understanding: how ARKit tracks and recognizes a room, what works without LiDAR, what the code does.
  - Planning: tickets with tasks and acceptance criteria, one branch per topic.
  - Building: most features since November, such as sign-in, offline sync, sharing, comments, the 3D view with export, the guided scan and the German translation.
  - Reviewing and refactoring: MVVM separation, dead code, Apple's Human Interface Guidelines.
  - Database: migrations, access rules and their tests.
  - Tests and documentation, including the README and the submission documents.

## How we worked with it

- For larger changes first a question, a draft or a ticket, then code. Questions often came with the rule not to change anything.
- The members decided what is built, left out or thrown away, and how the database is designed.
- Results were tried in the simulator and on iPhones; what did not fit went back as feedback.
- Changes went through branches and pull requests. Most commits made with the tool name it as co-author.

Checks used on generated code: compilation with strict concurrency, deterministic unit tests, UI tests, screenshot review, code review. Physical AR and live backend behavior were **not** verified by these checks.

## Recorded corrections of AI-generated code

The commits `88d4de7` and `ece3928` are from the history before the 2026-11-05 squash and are not reachable in this repo; all others are on `main`.

| When / commit | Problem in generated code | Fix |
|---|---|---|
| `88d4de7` | Animated scan miniature was invisible before its animation clock advanced; layout assertions still passed | Render existing geometry immediately; pixel test `testMiniatureRendersWithoutAnAnimationClock` |
| `ece3928` | Concurrent snapshot requests in the locked-view flow; stale callback could clear a valid drawing plane | `ViewCaptureRequest` rejects stale/duplicate requests; ordering test |
| `ece3928` | One render entity per edge, repeated searches, unbounded miniature work during long scans | Batched, bounded meshes and pressure-based detail reduction |
| 2026-10-27 | Pending map bytes survived a reset of the AR coordinate origin | `MapSaveTransaction` generation checks; callback-ordering tests |
| 2026-10-27 | Failed image reposition could reuse an old photo; slow selections overwrote newer ones | Image request tokens, explicit draft clearing |
| 2026-10-31 | `ViewThatFits` for the AR tools card would reset state and oscillate; a modifier chain exceeded the type checker; a test called a non-existent helper | Rejected before commit; split into `ARSessionFeedback`; test rewritten against real API |
| `c3f380b` | Hint texts that only said the obvious; little guidance when scanning | Texts removed; arrow, steps and filled surfaces added |
| `3491aa6` | Areas from tapped corners that were joined automatically were unusable | Replaced by simple shapes, level on the wall |
| `99c2e74` | Confirmation and password links ended on `localhost`, although the tests passed | Links open the app (`sitescope://auth`) |
| `23f8693` | Service logic in `Store` and in the 3D view instead of services and view models | Moved to `ImageService`, `CommentService` and a view model for the 3D view |
| `aac9e43` | `ObservableObject` with `@Published` instead of the newer `@Observable` | One observation model everywhere |
| `f8ede83` | After the move to `@Observable` the AR view was created again on every redraw of the room screen, so the scan flickered | One camera view per AR session |
| `84cca7a` | Drawing on the LiDAR mesh failed where the mesh had holes | Mesh removed; drawing uses the scanned surfaces |

These are project examples. The personal reflections of both members are in the root README (section KI-Nutzung).

## Handover topics every member should be able to explain

1. Room vs. session coordinates and the transform order `sessionFromRoom × pose` of a drawing.
2. Why loading an ARWorldMap is not proof of alignment; why notes hide on tracking loss.
3. How a room is found again after a scan, and what `coordinate_id` is for.
4. What lives in Postgres vs. Storage, and how RLS blocks outsiders and limits roles.
5. How offline changes wait, upload and are merged; what each test suite actually proves.
6. Error handling and lifecycle (background, interruption, permission denial).
7. The layer structure: views → view models → services → core.
