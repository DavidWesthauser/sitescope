# T-011 Comments

- Status: in progress · Priority: P0 · Who: together · Owner: — · Depends on: T-006
- Requirements: M8, G5

## Description

Members discuss a project, house or room in text comments with replies. Comments are online only, like everything outside a room. Photos and voice messages are dropped (team decision 2026-12-02); M8 asks for image and audio too, so H-002 agrees the deviation with the lecturer. The `comments` table on the hosted project keeps its `image_path` and `audio_path` columns; the app neither writes nor shows them.

## Tasks

- [x] `CommentsSection` on project, house and room; `CommentsView` lists threads, posts, replies, deletes; admins hide and show (`set_comment_hidden`); offline, loading, error and empty states. Rules in `Core/Comments.swift`.
- [ ] Remove the "Photo" and "Voice Message" labels from `CommentsView` and the image/audio wording from its doc comment and `Comment`; keep decoding the columns so old rows still load.

## Acceptance criteria

- [x] Unit tests: row mapping, threads, hidden parent, rights, text trimming and limit (`AccessTests`).
- [ ] pgTAP for the comment rules (T-029).
- [ ] UI test: add a comment and a reply; an empty comment can't be sent.
