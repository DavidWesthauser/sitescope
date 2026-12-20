# H-003 Create the Supabase project and check cloud sharing on two phones

- Status: done · Priority: P0 · Who: human · Owner: — · Depends on: H-001, T-003
- Requirements: G2, G3, M1, M4

## Description

A hosted backend exists, and a room created on phone A can be recognized on phone B through it.

## Tasks

- [x] Supabase project in the EU region with email and password sign-up (the hosted project exists since 2026-11-26; confirm region and settings).
- [x] Review and apply the migrations of T-029 (BACKEND_SETUP.md).
- [x] Create `sitescope/Resources/Secrets.xcconfig` on both Macs with the URL and publishable key. Never commit it.
- [x] Phone A: project, house, room, scan, drawing, share with B. Phone B: refresh, recognize the room, add a drawing. Phone A sees it.
- [x] Sign in with a third account and check it sees nothing.

## Acceptance criteria

- [x] The two-phone check passes; result recorded in STATUS.md.
- [x] The outsider account sees nothing.
- [x] A configured Release build runs on a phone (TestFlight).
