-- Signed-in users may update these columns of projects, houses, rooms and profiles again; every other column stays fixed after insert.
-- Without column-level UPDATE grants every update failed with "permission denied" (42501).
-- Which rows a user may update is still decided by the RLS update policies and the responsible guard.
-- Columns that do not exist on this database are skipped, so the file also runs where the room counter is still
-- called `revisions` instead of `changes_count`.
do $$
declare
  item record;
begin
  for item in
    select t.table_name, c.column_name
    from (values
      ('projects', array['name', 'description', 'responsible_id']),
      ('houses', array['name', 'description', 'responsible_id']),
      ('rooms', array['name', 'description', 'height', 'length', 'width', 'status', 'responsible_id',
                      'changes_count', 'revisions']),
      -- Users change their display name; admins the active state (guard_profile and the RLS policies check who).
      ('profiles', array['display_name', 'is_active'])
    ) as t(table_name, columns)
    cross join unnest(t.columns) as c(column_name)
    where exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = t.table_name and column_name = c.column_name)
  loop
    execute format('grant update (%I) on public.%I to authenticated', item.column_name, item.table_name);
  end loop;
end;
$$;
