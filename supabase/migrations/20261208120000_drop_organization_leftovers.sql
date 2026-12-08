-- The organizations table and the columns profiles.organization_id and projects.created_by_org were dropped, but
-- three functions still used them: creating a project, house or room failed with
-- `record "new" has no field "created_by_org"`, every access check with `relation "public.organizations" does not
-- exist`, and every profile update with `record "new" has no field "organization_id"`.
-- Same functions as before, without organizations.

create or replace function public.is_active_user() returns boolean
    language sql stable security definer
    set search_path to ''
    as $$
  select exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_active);
$$;

create or replace function public.set_creator() returns trigger
    language plpgsql security definer
    set search_path to ''
    as $$
begin
  new.created_by := coalesce(auth.uid(), new.created_by);
  new.created_at := now();
  new.responsible_id := coalesce(new.responsible_id, new.created_by);
  return new;
end;
$$;

create or replace function public.guard_profile() returns trigger
    language plpgsql security definer
    set search_path to ''
    as $$
begin
  if not public.is_admin() and new.is_active is distinct from old.is_active then
    raise exception 'Only admins change the active state' using errcode = '42501';
  end if;
  return new;
end;
$$;
