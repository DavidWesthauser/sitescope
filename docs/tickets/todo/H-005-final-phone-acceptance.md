# H-005 Final acceptance on phones

- Status: todo · Priority: P0 · Who: human · Owner: both · Depends on: H-003, T-006, T-008, T-009, T-010, T-011, T-012
- Requirements: M1, M2, M3, M4, M5, M6, M7, M8, M9, G1, G4, G5

## Description

Check every must-have on real phones with real accounts, including what the simulator cannot show.

## Tasks

- [ ] Repeat the H-001 core test with the final build.
- [ ] Register, sign in, relaunch, sign out; wrong password and no network show clear messages.
- [ ] Roles: admin, responsible, member and external can do exactly what DATABASE_API.md says; a removed member loses access.
- [ ] Offline: in airplane mode create a room, add a drawing, change its status and image, relaunch, reconnect. Everything appears once on the second phone.
- [ ] Comments: text, a photo, a voice message and a reply on project, house and room, seen and played by the second member (T-011).
- [ ] Deny camera access: explanation and Settings link appear.
- [ ] 3D view of a real scanned room matches the AR positions, is readable in light and dark mode, and the USDZ export opens in Quick Look with the photos upright (T-009).
- [ ] Shapes (rectangle, circle, triangle) are level on a wall; photos are upright and rotate (T-010).
- [ ] VoiceOver, largest text size and dark mode on the main and AR screens.

## Acceptance criteria

- [ ] Results recorded in STATUS.md; no must-have fails.
- [ ] Remaining bugs have tickets.
