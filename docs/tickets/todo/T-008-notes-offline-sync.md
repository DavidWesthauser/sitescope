# T-008 Offline use and sync

- Status: in progress · Priority: P0 · Who: together · Owner: — · Depends on: T-003, T-029 (server side), H-002
- Requirements: M1, M2, M4, G5, G7

## Description

Sign-in stays required, but a signed-in user can work inside rooms offline. Projects and houses are changed online and only cached for reading; rooms, their description, dimensions, status, scan and drawings are saved on the phone first and uploaded later. A room row is written with its `changes_count`; its scan data and drawings go to the storage-bucket as one JSON file per change (T-029). Until the bucket runs on the hosted project, room uploads fail and stay queued.

## Tasks

- [x] Offline use: cached session, local data readable and room work writable without network, sync status in the bottom bar instead of blocking errors.
- [x] Local-first storage per account (`sitescope/accounts/<user>/`). The old on-device file (`sitescope/local.json`) is left untouched and not imported.
- [x] Persistent queue: uploads on reconnect, foreground and refresh, files before records, retried, surviving relaunch (`SyncService`, `LocalDataStore`).
- [x] Conflicts by `changes_count`, never device clocks; per-field merge of the row, three-way merge of drawings (`ScanMerge`); last change wins behind `ConflictPolicy` (H-002 is open). An edit beats a delete. A different scan already on the server turns the phone's scan into a new room with its drawings. Resolved conflicts show as notices.
- [x] UI: per-item state (waiting, failed with retry), inline Sync section, list of failed changes and notices in Settings.

## Acceptance criteria

- [ ] Unit tests with a fake server (`SyncTests`): room create, edit, delete, drawings, retry, relaunch, each conflict rule, one copy per account. Written; run them on the simulator (T-015).
- [ ] Simulator: offline changes show as waiting and upload when back online (needs the bucket on the hosted project, T-029).
- [ ] A human confirms on a phone: airplane mode, edits, back online, second phone sees them.
