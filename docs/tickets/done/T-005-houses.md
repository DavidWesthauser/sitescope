# T-005 Project → House → Room

- Status: done · Priority: P0 · Who: agent · Owner: — · Depends on: T-003
- Requirements: M9, M1

## Description

A project contains houses, a house contains rooms (DATABASE_API.md).

## Tasks

- [x] `House` model; the hosted design has `houses` with RLS and cascade.
- [x] Screens to browse, create, rename, describe and delete houses, with empty states and room counts (`ProjectView`, `HouseView`).
- [x] Houses are changed online and cached on the phone for reading; rooms work offline (T-008).

## Acceptance criteria

- [x] Hierarchy checked in the simulator against the hosted project (2026-11-28, STATUS.md).
- Moved: pgTAP for houses to T-029; running `testCreateProjectHouseRoomRenameAndDelete` to T-015.
