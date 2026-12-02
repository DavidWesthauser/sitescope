# T-006 Roles and access

- Status: in progress · Priority: P0 · Who: together · Owner: — · Depends on: H-002
- Requirements: M5, G3

## Description

Access levels from DATABASE_API.md decide what someone may do, enforced on the server: 4 admin (global), 3 responsible, 2 member, 1 external, 0 none, granted per project, house or room and inherited downwards. The app only hides what the server would refuse (`Core/Access.swift`). A human reviews the policies.

## Tasks

- [x] App: show and grant `member`/`external` at project, house and room scope (`grant_access`, `scope_level`), hand over responsibility (T-003).
- [x] Swift `AccessLevel` decides the controls on project, house and room screens.
- [x] People section on project, house and room: Share adds by email; a person opens role, Make Responsible and Remove Access.
- [ ] Role change without the email: the app calls `change_access_role` by grant id (branch `T-006-change-role-without-email`); a human reviews `supabase/migrations/20261202140000_change_access_role.sql` and runs it on the hosted project.
- [ ] Check the People section with a second account: invite, change role, remove.
- [ ] Check the administration screens with an admin account.

## Acceptance criteria

- [x] Unit tests: each level unlocks exactly its rows of the permission table; an unknown level gives no rights (`AccessTests`).
- [ ] pgTAP: allowed and denied actions match the table; a removed member reads nothing (T-029).
- [ ] UI test: invite, change role, remove; an external person sees no edit controls.
- [ ] A human reviewed the policies.
