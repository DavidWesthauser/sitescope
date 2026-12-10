-- Photos and voice messages on comments. The comments table already has image_path and audio_path; the files go to
-- the storage-bucket next to the place's other files, named comment-<comment id>.jpg or .m4a.
-- Everyone who can comment on a place (level >= 1) may upload these two kinds of file there, while every other file
-- still needs level 2 in a room and level 3 on a project or house. Authors may delete their own comment's files;
-- the responsible person (level 3) may delete any file, as before.

create or replace function public.is_comment_file(path text) returns boolean
    language sql immutable
    set search_path to ''
    as $$
  select path ~ '(^|/)comment-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|m4a)$';
$$;

create or replace function public.storage_can_write(path text) returns boolean
    language sql stable security definer
    set search_path to ''
    as $$
  select s.p is not null and public.scope_level(s.p, s.h, s.r) >= case
    when public.is_comment_file(path) then 1
    when s.r is not null then 2
    else 3
  end
  from public.storage_scope(path) s;
$$;

create or replace function public.storage_can_delete(path text) returns boolean
    language sql stable security definer
    set search_path to ''
    as $$
  select s.p is not null and (
    public.scope_level(s.p, s.h, s.r) >= 3
    or (public.is_comment_file(path) and exists (
      select 1 from public.comments c
      where c.author_id = auth.uid() and (c.image_path = path or c.audio_path = path)))
  )
  from public.storage_scope(path) s;
$$;

grant execute on function public.is_comment_file(text) to authenticated;
