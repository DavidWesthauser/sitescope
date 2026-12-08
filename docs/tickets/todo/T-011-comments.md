# T-011 Comments

- Status: in progress · Priority: P0 · Who: together · Owner: — · Depends on: T-006
- Requirements: M8, G5

## Description

Members discuss a project, house or room in comments with replies, laid out like YouTube's: a card with the count and the newest comment opens all of them in a sheet. Comments have text, a photo and/or a voice message (decided 2026-12-08, reversing the text-only decision of 2026-12-02). Comments are online only, like everything outside a room. The files are in the storage-bucket next to the place's other files, named `comment-<comment id>.jpg` / `.m4a`; `comments.image_path` and `audio_path` point at them, so the list knows which comments have files without asking the bucket.

## Tasks

- [x] `CommentsSection` on project, house and room; `CommentsView` lists threads, posts, replies, deletes; admins hide and show (`set_comment_hidden`); offline, loading, error and empty states. Rules in `Core/Comments.swift`.
- [x] YouTube-style layout: avatar, name · time, text, Reply and a menu per comment, replies fold out under their comment, composer with avatar at the bottom; 44 pt targets.
- [x] Photos (library or camera, scaled to 1600 px JPEG) and voice messages (AAC, at most 2 minutes) in the composer, shown in the list with a full-screen photo and play/stop (`CommentMedia.swift`). Files upload first and are removed again if the comment fails; deleting a comment deletes its files first.
- [x] Database: `supabase/migrations/20261208130000_comment_attachments.sql` lets everyone who may comment upload comment files (level ≥ 1) and authors delete their own; applied on the hosted project 2026-12-08.
- [ ] Replies removed together with a deleted comment leave their files behind (only the responsible person can delete those).

## Acceptance criteria

- [x] Unit tests: row mapping, threads, hidden parent, rights, text trimming and limit (`AccessTests`); file names match the database rule and a comment needs text or a file (`CommentAttachmentTests`); the request names the comment id and files (`BackendTests`).
- [ ] pgTAP for the comment rules (T-029).
- [ ] UI test: add a comment and a reply; an empty comment can't be sent.
- [ ] A human records a voice message and adds a photo on a phone, and another account plays and opens them.
