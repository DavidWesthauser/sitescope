# H-003 Create the Supabase project and check cloud sharing on two phones

- Status: done · Priority: P0 · Who: human · Owner: — · Depends on: H-001, T-003
- Requirements: G2, G3, M1, M4

## Description

A hosted backend exists, and rooms are shared through it.

## Tasks

- [x] Supabase project in the EU region with email and password sign-up.
- [x] Migrations of T-029 applied (BACKEND_SETUP.md).
- [x] The app runs against the hosted project with `Secrets.xcconfig`, which is never committed.
- [x] Access rules checked: an account without a grant sees nothing (`supabase/tests/`).
- [x] A configured Release build is in TestFlight.
