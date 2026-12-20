# T-015 Tests, README and seed data

- Status: done · Priority: P0 · Who: agent · Owner: — · Depends on: T-006, T-008, T-009, T-011, T-029
- Requirements: G6, P4, grading "Automatisierte Tests", technical rules "README", "Reproduzierbares Backend-Setup"

## Description

A grader can set up, test and use the app from a clean clone. Features bring their own tests; this adds the central flows and the documentation. Personal reflections are H-006.

## Tasks

- [x] UI tests run without a hosted account: a mock backend (`-uiTestMockBackend`) or the local Supabase with seed accounts; no skipped tests. Done 2026-12-10: `FakeSupabase` (`-fakeServer`).
- [x] UI flows: wrong then right password, create/rename/delete a room, offline room that survives a relaunch and uploads, view-only, sharing, comment (`UserFlowTests`).
- [x] Run `sitescopeAppTests` (`SyncTests`, `BackendTests`, `StoreTests`, `ARLayoutTests`) and the UI tests on the simulator; none ran after T-008.
- [x] README: install, tests, user guide, NICE-TO-HAVE list, limitations, AI tools; every command tried.
- [x] Seed data (`supabase/seed.sql`): one account per level, a project with a house, two rooms and a comment with a reply; BACKEND_SETUP.md from zero.

## Acceptance criteria

- [x] All suites green from a clean clone, at least three flows and one error case.
- [x] `supabase db reset` loads the seed and `supabase test db` passes.
