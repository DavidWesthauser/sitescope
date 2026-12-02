# T-029 Database: migrations, storage and pgTAP

- Status: todo · Priority: P0 · Who: together · Owner: — · Depends on: T-003
- Requirements: M1, M2, M3, M4, G2, G3, reproducible backend

## Description

The hosted project runs the design in DATABASE_API.md (created in the SQL editor on 2026-11-26), with `description` on projects, houses and rooms and the room counter `changes_count`. The app (T-003, T-008) needs no other table or column: a room's scan data and its drawings are one JSON file per room change in the storage-bucket (`RoomScan`, `StoragePaths.scanData`, `<project>/<house>/<room>/scan-<n>.json`), next to the scan, photo and image files. There is no `drawings` table and no scan columns on `rooms`.

What is missing is the bucket on the hosted project and a reproducible copy of the database in Git. Nothing runs on the hosted project before a human reviewed the SQL. No existing function, policy or grant is replaced.

## Tasks

- [x] Storage: private bucket `storage-bucket` with policies by path (`supabase/migrations/20261202120000_storage_bucket.sql`).
- [x] Column update grants on projects, houses and rooms (`supabase/migrations/20261202130000_update_grants.sql`).
- [ ] Put the hosted design into Git as the first migration (ordered before the two above), marked as applied on the hosted project.
- [ ] A human reviews the bucket and grants SQL, then runs it on the hosted project. Until then, room uploads fail and stay "couldn't upload".
- [ ] Creating a project accepts any `responsible_id`; add a guard so only an admin may set someone else.
- [ ] pgTAP in `supabase/tests/`: outsiders read nothing; a profile changes only by its owner; houses invisible to outsiders and delete cascades; allowed and denied actions per level (T-006); a removed member reads nothing; comment rules (any level ≥ 1 posts, own delete, responsible deletes any, hidden only for admins); storage paths by level.

## Acceptance criteria

- [ ] `supabase db reset` rebuilds the hosted design plus both migrations locally, and `supabase test db` passes.
- [ ] A human reviewed the SQL; afterwards the hosted schema equals `supabase/migrations/`.
- [ ] The app syncs a room with its scan and drawings to the hosted project and back to a second phone (H-003).
