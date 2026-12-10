-- Test data for the local stack only: `supabase db reset` loads it after the migrations.
-- Never run it on the hosted project. Every account has the password sitescope-local-2026!
--
--   admin@sitescope.test     administrator (level 4 everywhere)
--   manager@sitescope.test   responsible for "Demo project" (level 3)
--   member@sitescope.test    member on "Demo project" (level 2: adds rooms, scans, draws)
--   viewer@sitescope.test    external on house "Main building" (level 1: views only)
--   outsider@sitescope.test  no access (level 0)
--
-- Rooms are not scanned: a room map only comes from scanning on a phone.

insert into auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, email_change, email_change_token_new, recovery_token
)
select
    '00000000-0000-0000-0000-000000000000', u.id, 'authenticated', 'authenticated', u.email,
    extensions.crypt('sitescope-local-2026!', extensions.gen_salt('bf')), now(),
    '{"provider":"email","providers":["email"]}', jsonb_build_object('display_name', u.display_name), now(), now(),
    '', '', '', ''
from (values
    ('00000000-0000-0000-0000-00000000000a'::uuid, 'admin@sitescope.test', 'Admin'),
    ('11111111-1111-1111-1111-111111111111'::uuid, 'manager@sitescope.test', 'Manager'),
    ('22222222-2222-2222-2222-222222222222'::uuid, 'member@sitescope.test', 'Member'),
    ('33333333-3333-3333-3333-333333333333'::uuid, 'viewer@sitescope.test', 'Viewer'),
    ('44444444-4444-4444-4444-444444444444'::uuid, 'outsider@sitescope.test', 'Outsider')
) as u (id, email, display_name);

-- Sign-in with email and password needs an identity per user. The profiles come from the trigger on auth.users.
insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
select gen_random_uuid(), id, id::text, jsonb_build_object('sub', id::text, 'email', email), 'email', now(), now(), now()
from auth.users
where email like '%@sitescope.test';

insert into public.admins (user_id) values ('00000000-0000-0000-0000-00000000000a');

-- Without a signed-in user the creator triggers keep `created_by` as given here.
insert into public.projects (id, name, description, responsible_id, created_by)
values (
    'aaaaaaaa-0000-0000-0000-000000000001', 'Demo project', 'Renovation of the main building.',
    '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111111'
);

insert into public.houses (id, project_id, name, responsible_id, created_by)
values (
    'bbbbbbbb-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'Main building',
    '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111111'
);

insert into public.rooms (id, house_id, project_id, name, description, height, length, width, status, responsible_id,
                          created_by)
values
    ('cccccccc-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000001',
     'aaaaaaaa-0000-0000-0000-000000000001', 'Kitchen', 'Replace the sockets next to the window.', 2.50, 4.20, 3.10,
     'in_progress', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111111'),
    ('cccccccc-0000-0000-0000-000000000002', 'bbbbbbbb-0000-0000-0000-000000000001',
     'aaaaaaaa-0000-0000-0000-000000000001', 'Workshop', null, null, null, null,
     'planned', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222');

insert into public.access_grants (user_id, role, project_id, house_id, created_by)
values
    ('22222222-2222-2222-2222-222222222222', 'member', 'aaaaaaaa-0000-0000-0000-000000000001', null,
     '11111111-1111-1111-1111-111111111111'),
    ('33333333-3333-3333-3333-333333333333', 'external', 'aaaaaaaa-0000-0000-0000-000000000001',
     'bbbbbbbb-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111');

-- One comment with a reply on the kitchen; the comment trigger keeps `author_id` as given here.
insert into public.comments (id, author_id, project_id, house_id, room_id, body)
values (
    'dddddddd-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111',
    'aaaaaaaa-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000001',
    'cccccccc-0000-0000-0000-000000000001', 'Please check the fuse box first.'
);

insert into public.comments (author_id, project_id, house_id, room_id, parent_id, body)
values (
    '22222222-2222-2222-2222-222222222222', 'aaaaaaaa-0000-0000-0000-000000000001',
    'bbbbbbbb-0000-0000-0000-000000000001', 'cccccccc-0000-0000-0000-000000000001',
    'dddddddd-0000-0000-0000-000000000001', 'Done, the kitchen circuit is F3.'
);
