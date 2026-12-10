# T-029 Database: migrations, storage and pgTAP

- Status: todo · Priority: P0 · Who: together · Owner: — · Depends on: T-003
- Requirements: M1, M2, M3, M4, G2, G3, reproducible backend

## Description

The hosted project runs the design in DATABASE_API.md (created in the SQL editor on 2026-11-26), with `description` on projects, houses and rooms and the room counter `changes_count`. The app (T-003, T-008) needs no other table or column: a room's scan data and its drawings are one JSON file per room change in the storage-bucket (`RoomScan`, `StoragePaths.scanData`, `<project>/<house>/<room>/scan-<n>.json`), next to the scan, photo and image files. There is no `drawings` table and no scan columns on `rooms`.

The bucket and its policies exist on the hosted project. On 2026-12-08, at the team's request, three migrations were run there: the update grants (now also for profiles), removing the organization leftovers from `set_creator`, `is_active_user` and `guard_profile` (creating records and sharing failed after the organizations table was dropped), and comment files for everyone who may comment. Since 2026-12-08 the design is in Git as the first migration and a seed file exists. Missing: a human review, the migration history on the hosted project, and pgTAP.

## Tasks

- [x] Storage: private bucket `storage-bucket` with policies by path (`supabase/migrations/20261202120000_storage_bucket.sql`).
- [x] Column update grants on projects, houses, rooms and profiles (`supabase/migrations/20261202130000_update_grants.sql`); run on the hosted project 2026-12-08 (saving a scan failed with `permission denied for table rooms`).
- [x] Organization leftovers removed (`supabase/migrations/20261208120000_drop_organization_leftovers.sql`); run on the hosted project 2026-12-08.
- [x] Comment photos and voice messages (`supabase/migrations/20261208130000_comment_attachments.sql`, T-011); run on the hosted project 2026-12-08.
- [x] Put the hosted design into Git as the first migration, ordered before the others (`supabase/migrations/20261126120000_schema.sql`, read from the hosted project 2026-12-08).
- [x] Seed data with one account per level (`supabase/seed.sql`); `supabase db reset` runs migrations and seed locally (2026-12-08).
- [ ] Mark the migrations as applied on the hosted project (`supabase migration repair`), so `db push` cannot run them again. Changes the hosted project: only with the team's go-ahead.
- [ ] A human reviews the four migrations against the hosted project.
- [ ] Creating a project accepts any `responsible_id`; add a guard so only an admin may set someone else.
- [x] pgTAP in `supabase/tests/` (2026-12-10; not covered: cascades and a removed member): outsiders read nothing; a profile changes only by its owner; houses invisible to outsiders and delete cascades; allowed and denied actions per level (T-006); a removed member reads nothing; comment rules (any level ≥ 1 posts, own delete, responsible deletes any, hidden only for admins); storage paths by level.

## Acceptance criteria

- [ ] `supabase db reset` rebuilds the hosted design plus both migrations locally, and `supabase test db` passes.
- [ ] A human reviewed the SQL; afterwards the hosted schema equals `supabase/migrations/`.
- [ ] The app syncs a room with its scan and drawings to the hosted project and back to a second phone (H-003).
