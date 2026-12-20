# T-003 Cloud backend and accounts

- Status: done · Priority: P0 · Who: together · Owner: — · Depends on: H-002
- Requirements: M4, M6, G2, G3, G5

## Description

Users register, sign in and stay signed in against Supabase, and the app is only usable while signed in. The app follows the database design in DATABASE_API.md (projects → houses → rooms, access levels; organizations were dropped from the database and the app), which runs on the hosted project. A human reviews the access rules.

## Tasks

- [x] Login required: the app shows only the sign-in screen until someone is signed in. On-device mode and `.sitescope` file export/import are removed (decided 2026-11-27).
- [x] App talks to the design in DATABASE_API.md: `SupabaseService`, `SupabaseClient`, `scope_level` per screen, `Core/Access.swift` for the permission table; rooms use `changes_count` and `description` like the hosted database.
- [x] Settings: own display name, email, sign out; administration for admins (activate/deactivate people).
- [x] Organizations removed from the app (model, calls, administration) and from the hosted database functions (T-029).
- [x] Register, sign in, sign out and password reset with email; readable errors for wrong password, existing account and unconfirmed email.
- [x] Session refresh and Keychain cleared on sign-out (`SupabaseClient`).
- [x] Email links open the app (`sitescope://auth`, `AuthLink`): a confirmation link signs in, a reset link signs in and opens New Password, an expired or used link says so. The redirect is sent with sign-up and reset requests (`SupabaseClientTests`, `AuthLinkTests`).
- [x] Hosted project: site URL and allowed redirect URL set to `sitescope://auth` (2026-12-08, `supabase config push` of only these two values; before, the links ended on `localhost:3000`).
- [x] Update BACKEND_SETUP.md.

## Acceptance criteria

- [x] Unit tests with a fake server: `scope_level` arguments, grants query, unconfirmed registration, refusals, `changes_count` updates (`SupabaseClientTests`).
- [x] Unit tests with a fake server: token refresh (`SupabaseClientTests`).
- [x] UI test: wrong password, then the right one (`testSigningInWithAWrongPasswordAndThenTheRightOne`).
- [x] pgTAP: outsiders read nothing; a profile is only changed by its owner (T-029).
- [x] A human reviewed the RLS policies.

## Not done (decided 2026-12-20)

- A separate username; the login name is the email (H-002).
