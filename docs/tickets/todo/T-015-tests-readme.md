# T-015 Tests, README and seed data

- Status: todo · Priority: P0 · Who: agent · Owner: — · Depends on: T-006, T-008, T-009, T-011, T-029
- Requirements: G6, P4, grading "Automatisierte Tests", technical rules "README", "Reproduzierbares Backend-Setup"

## Description

A grader can set up, test and use the app from a clean clone. Features bring their own tests; this adds the central flows and the documentation. Personal reflections are H-006.

## Tasks

- [ ] UI tests run without a hosted account: a mock backend (`-uiTestMockBackend`) or the local Supabase with seed accounts; no skipped tests. Today the hierarchy test skips without `sitescope_TEST_EMAIL`/`PASSWORD`.
- [ ] UI flows: sign in, wrong password, project → house → room with relaunch (`testCreateProjectHouseRoomRenameAndDelete`), room description and status with relaunch, comment, offline room change that syncs.
- [ ] Run `sitescopeAppTests` (`SyncTests`, `BackendTests`, `StoreTests`, `ARLayoutTests`) and the UI tests on the simulator; none ran after T-008.
- [ ] README: install, tests, user guide, NICE-TO-HAVE list, limitations, AI tools; every command tried.
- [ ] Seed data (`supabase/seed.sql`): an admin, a responsible person, a member and an external person, two houses, rooms and comments; BACKEND_SETUP.md from zero; how to get a real room scan.

## Acceptance criteria

- [ ] All suites green from a clean clone, at least three flows and one error case.
- [ ] `supabase db reset` loads the seed and `supabase test db` passes.
