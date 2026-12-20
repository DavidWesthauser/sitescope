# Backend setup (Supabase)

Database design, rights and API: [DATABASE_API.md](DATABASE_API.md). The app needs a configured backend; without one it shows only the sign-in screen with a hint.

## Hosted project

- Project `sitescope Project` (ref `cnxtzzvedkihcxxwsepo`, EU Frankfurt). It runs the design from DATABASE_API.md, created in the SQL editor on 2026-11-26.
- Its schema is in `supabase/migrations/`: `20261126120000_schema.sql` was read from the project on 2026-12-08 (`supabase db dump --remote -s public`, plus the trigger on `auth.users`); the later files were run in the SQL editor (the hosted bucket already allowed voice messages, so the last one was not needed there). None is recorded in the project's migration history, so never run `supabase db push` or `supabase db reset --linked` against it: push would run everything again.
- Its bucket `storage-bucket` was created before the bucket migration, so it has no size limit and no allowed file types; a new instance gets 100 MB and the types from the migration.
- Email/password sign-in: Dashboard → **Authentication → Providers → Email**. *Confirm email* may be off for a test-only project.
- Email links back to the app: Dashboard → **Authentication → URL Configuration** → add `sitescope://auth` to **Redirect URLs** (and set it as **Site URL** if nothing else uses the project). Without it, the confirmation and password reset links end on `localhost`: confirming still works, but no new password can be set.
- Admins: in the SQL editor, `insert into public.admins (user_id) select id from auth.users where email = '…';`. The app cannot make admins.
- Never put the database password, a secret key or the service-role key into the app or Git.

## Configure the app

1. Copy `sitescope/Resources/Secrets.example.xcconfig` to `sitescope/Resources/Secrets.xcconfig` (git-ignored).
2. Fill in the Project URL and the **publishable** key (`sb_publishable_…`) from the dashboard's **Connect** dialog:
   ```xcconfig
   SUPABASE_URL = https:/$()/cnxtzzvedkihcxxwsepo.supabase.co
   SUPABASE_ANON_KEY = sb_publishable_REPLACE_ME
   ```
   Keep `https:/$()/` exactly: in xcconfig `//` starts a comment. No quotes.
3. Build. The app opens on the sign-in screen; register or sign in (passwords need at least 6 characters, Supabase's default).

## Local stack (CLI + Docker)

`supabase start` runs a local stack (`supabase/config.jsonc`); `supabase db reset` rebuilds it from `supabase/migrations/` and loads `supabase/seed.sql`. Checked on 2026-12-08: every migration runs, and the seed accounts see what their level allows. The app only accepts `https` URLs, so it cannot use the local stack directly.

## New instance with seed data

For a new, empty Supabase project only: `supabase link --project-ref <ref>`, then `supabase db push --include-seed`. Then set up email sign-in and the redirect URL as above.

Seed accounts (password `sitescope-local-2026!`): `admin@` (admin), `manager@` (responsible for "Demo project"), `member@` (member on it), `viewer@` (external on house "Main building"), `outsider@` (no access), all `@sitescope.test`.

## Tests

The app's tests need no backend and no account. The database tests run on the local stack: `supabase start && supabase db reset --local && supabase test db`.
