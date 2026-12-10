-- The access rules of the real database, with the accounts of seed.sql. The app only hides buttons; these rules are
-- what keeps someone out who talks to the API directly. Run: supabase start && supabase db reset && supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(26);

-- Acts as one of the seed accounts, the way the API does for a signed-in user.
create function pg_temp.sign_in(email text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object(
    'sub', (select id from auth.users u where u.email = sign_in.email || '@sitescope.test'),
    'role', 'authenticated')::text, true);
end;
$$;

-- A second house, to check that a share on one house does not open the other one.
insert into public.houses (id, project_id, name, responsible_id, created_by)
values ('bbbbbbbb-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000001', 'Annex',
        '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111111');
insert into public.rooms (id, house_id, project_id, name, responsible_id, created_by)
values ('cccccccc-0000-0000-0000-000000000003', 'bbbbbbbb-0000-0000-0000-000000000002',
        'aaaaaaaa-0000-0000-0000-000000000001', 'Attic',
        '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111111');

-- Nobody without an account --------------------------------------------------------------------------------------
set local role anon;
select is_empty('select 1 from public.projects', 'without signing in, no project is readable');
reset role;

-- Outsider: no share at all --------------------------------------------------------------------------------------
select pg_temp.sign_in('outsider');
set local role authenticated;
select is_empty('select 1 from public.projects', 'an outsider sees no project');
select is_empty('select 1 from public.rooms', 'an outsider sees no room');
select is_empty('select 1 from public.comments', 'an outsider sees no comment');
select throws_ok(
  $$select public.grant_access('outsider@sitescope.test', 'member', 'aaaaaaaa-0000-0000-0000-000000000001')$$,
  '42501', null, 'an outsider cannot give themselves access');
reset role;

-- Viewer: external on "Main building" only -----------------------------------------------------------------------
select pg_temp.sign_in('viewer');
set local role authenticated;
select results_eq('select name from public.rooms order by name', array['Kitchen', 'Workshop'],
  'a share on one house shows its rooms and not those of the other house');
select is_empty(
  $$update public.rooms set name = 'Hacked' where id = 'cccccccc-0000-0000-0000-000000000001' returning 1$$,
  'a viewer cannot change a room');
select is_empty($$delete from public.rooms where id = 'cccccccc-0000-0000-0000-000000000001' returning 1$$,
  'a viewer cannot delete a room');
select throws_ok(
  $$insert into public.rooms (house_id, project_id, name) values ('bbbbbbbb-0000-0000-0000-000000000001',
    'aaaaaaaa-0000-0000-0000-000000000001', 'New')$$, '42501', null, 'a viewer cannot add a room');
select lives_ok(
  $$insert into public.comments (id, author_id, project_id, house_id, body) values (
    'dddddddd-0000-0000-0000-000000000009', '11111111-1111-1111-1111-111111111111',
    'aaaaaaaa-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000001', 'Signed as the manager?')$$,
  'a viewer can comment');
select is((select author_id from public.comments where id = 'dddddddd-0000-0000-0000-000000000009'),
  '33333333-3333-3333-3333-333333333333'::uuid, 'and cannot sign the comment with someone else''s name');
select ok(not public.storage_can_write('aaaaaaaa-0000-0000-0000-000000000001/bbbbbbbb-0000-0000-0000-000000000001/'
  || 'cccccccc-0000-0000-0000-000000000001/room-1.json'), 'a viewer cannot overwrite a scan');
select ok(not public.storage_can_read('aaaaaaaa-0000-0000-0000-000000000001/bbbbbbbb-0000-0000-0000-000000000002/'
  || 'cccccccc-0000-0000-0000-000000000003/room-1.json'), 'a viewer cannot read a scan in the other house');
reset role;

-- Member: edits, but does not manage -----------------------------------------------------------------------------
select pg_temp.sign_in('member');
set local role authenticated;
select isnt_empty(
  $$update public.rooms set status = 'built' where id = 'cccccccc-0000-0000-0000-000000000001' returning 1$$,
  'a member can edit a room');
select is_empty($$delete from public.rooms where id = 'cccccccc-0000-0000-0000-000000000001' returning 1$$,
  'a member cannot delete a room');
select throws_ok(
  $$update public.rooms set responsible_id = '22222222-2222-2222-2222-222222222222'
    where id = 'cccccccc-0000-0000-0000-000000000001'$$, '42501', null,
  'a member cannot make themselves responsible for a room');
select throws_ok(
  $$select public.grant_access('outsider@sitescope.test', 'member', 'aaaaaaaa-0000-0000-0000-000000000001')$$,
  '42501', null, 'a member cannot share the project');
select is_empty($$update public.profiles set display_name = 'Hacked'
  where user_id = '11111111-1111-1111-1111-111111111111' returning 1$$, 'nobody renames someone else');
reset role;

-- Responsible person ---------------------------------------------------------------------------------------------
select pg_temp.sign_in('manager');
set local role authenticated;
select lives_ok(
  $$select public.grant_access('outsider@sitescope.test', 'external', 'aaaaaaaa-0000-0000-0000-000000000001')$$,
  'the responsible person can share the project');
select isnt_empty($$delete from public.rooms where id = 'cccccccc-0000-0000-0000-000000000002' returning 1$$,
  'the responsible person can delete a room');
select throws_ok($$select public.set_comment_hidden('dddddddd-0000-0000-0000-000000000001', true)$$,
  '42501', null, 'only admins hide comments');
reset role;

-- Taking rights away ---------------------------------------------------------------------------------------------
select pg_temp.sign_in('admin');
set local role authenticated;
select public.set_comment_hidden('dddddddd-0000-0000-0000-000000000001', true);
update public.profiles set is_active = false where user_id = '22222222-2222-2222-2222-222222222222';
reset role;

select pg_temp.sign_in('viewer');
set local role authenticated;
select is_empty($$select 1 from public.comments where id = 'dddddddd-0000-0000-0000-000000000001'$$,
  'a hidden comment is gone for everyone but admins');
reset role;

select pg_temp.sign_in('member');
set local role authenticated;
select is_empty('select 1 from public.rooms', 'a deactivated account sees nothing, despite its share');
select throws_ok($$update public.profiles set is_active = true where user_id = auth.uid()$$,
  '42501', null, 'and cannot reactivate itself');
reset role;

-- Files ----------------------------------------------------------------------------------------------------------
select ok(not public, 'files are not public') from storage.buckets where id = 'storage-bucket';
-- Every type the app uploads: scans, photos, scan data and voice messages (CommentAttachment.contentType).
select ok(allowed_mime_types @> array['application/octet-stream', 'image/jpeg', 'image/png', 'application/json',
  'audio/mp4'], 'the bucket takes every kind of file the app uploads') from storage.buckets where id = 'storage-bucket';

select * from finish();
rollback;
