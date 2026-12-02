-- Storage for room scans, scan data, photos and the images of projects, houses and rooms.
-- Requires the rights design from docs/DATABASE_API.md (scope_level, project_visible, house_visible), which runs
-- on the hosted project but is not a migration in this repository yet.
-- Paths are built by StoragePaths (sitescope/Core/RoomScan.swift); the bucket name is Backend.bucket.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('storage-bucket', 'storage-bucket', false, 100000000,
        array['application/octet-stream', 'image/jpeg', 'image/png', 'application/json'])
on conflict (id) do nothing;

-- The project, house and room ids of a path; all null when the path has another shape,
-- contains no valid ids, or the ids do not belong together.
create or replace function public.storage_scope(path text, out p uuid, out h uuid, out r uuid)
language plpgsql stable security definer set search_path = '' as $$
declare
  parts text[] := string_to_array(path, '/');
  depth int := coalesce(array_length(parts, 1), 0);
begin
  if depth not between 2 and 4 then return; end if;
  begin
    p := parts[1]::uuid;
    if depth >= 3 then h := parts[2]::uuid; end if;
    if depth = 4 then r := parts[3]::uuid; end if;
  exception when invalid_text_representation then
    p := null; h := null; r := null;
    return;
  end;
  if (h is not null and not exists (select 1 from public.houses where id = h and project_id = p))
     or (r is not null and not exists (select 1 from public.rooms where id = r and house_id = h)) then
    p := null; h := null; r := null;
  end if;
end;
$$;

-- Read: room files from external (1) up; project and house images for everyone who may see that
-- project or house, also only for navigation.
create or replace function public.storage_can_read(path text) returns boolean
language sql stable security definer set search_path = '' as $$
  select s.p is not null and case
    when s.r is not null then public.scope_level(s.p, s.h, s.r) >= 1
    when s.h is not null then public.house_visible(s.p, s.h)
    else public.project_visible(s.p)
  end
  from public.storage_scope(path) s;
$$;

-- Write (upload and replace): the level needed to edit the record, member (2) for room files,
-- responsible (3) for project and house images.
create or replace function public.storage_can_write(path text) returns boolean
language sql stable security definer set search_path = '' as $$
  select s.p is not null and public.scope_level(s.p, s.h, s.r) >= case when s.r is not null then 2 else 3 end
  from public.storage_scope(path) s;
$$;

-- Delete: responsible (3) and admins. The app itself never deletes files.
create or replace function public.storage_can_delete(path text) returns boolean
language sql stable security definer set search_path = '' as $$
  select s.p is not null and public.scope_level(s.p, s.h, s.r) >= 3
  from public.storage_scope(path) s;
$$;

revoke all on function public.storage_scope(text), public.storage_can_read(text), public.storage_can_write(text),
  public.storage_can_delete(text) from public, anon;
grant execute on function public.storage_scope(text), public.storage_can_read(text), public.storage_can_write(text),
  public.storage_can_delete(text) to authenticated;

drop policy if exists storage_read on storage.objects;
create policy storage_read on storage.objects for select to authenticated
  using (bucket_id = 'storage-bucket' and public.storage_can_read(name));
drop policy if exists storage_insert on storage.objects;
create policy storage_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'storage-bucket' and public.storage_can_write(name));
-- Needed because the app replaces images (upload with overwrite).
drop policy if exists storage_update on storage.objects;
create policy storage_update on storage.objects for update to authenticated
  using (bucket_id = 'storage-bucket' and public.storage_can_write(name))
  with check (bucket_id = 'storage-bucket' and public.storage_can_write(name));
drop policy if exists storage_delete on storage.objects;
create policy storage_delete on storage.objects for delete to authenticated
  using (bucket_id = 'storage-bucket' and public.storage_can_delete(name));
