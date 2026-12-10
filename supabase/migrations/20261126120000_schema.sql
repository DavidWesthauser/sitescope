-- The rights design from docs/DATABASE_API.md as it runs on the hosted project: tables, row-level security,
-- functions and triggers of the public schema. Read from the hosted project on 2026-12-08 with
-- `supabase db dump --remote -s public` (only reading), plus the trigger on auth.users from pg_trigger.
-- The design was created in the SQL editor on 2026-11-26, so its date goes first; the later migrations change
-- parts of it again and run unchanged on top.
-- Not recorded in the hosted project's migration history: never `supabase db push` this file there.

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;


CREATE SCHEMA IF NOT EXISTS "public";


ALTER SCHEMA "public" OWNER TO "pg_database_owner";


COMMENT ON SCHEMA "public" IS 'standard public schema';



CREATE OR REPLACE FUNCTION "public"."grant_access"("target_email" "text", "new_role" "text", "p" "uuid", "h" "uuid" DEFAULT NULL::"uuid", "r" "uuid" DEFAULT NULL::"uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare target uuid;
begin
  if new_role not in ('member', 'external') then raise exception 'Invalid role'; end if;
  if public.scope_level(p, h, r) < 3 then
    raise exception 'Only the responsible person or an admin can grant access' using errcode = '42501';
  end if;
  select u.id into target from auth.users u join public.profiles pr on pr.user_id = u.id
  where lower(u.email) = lower(trim(target_email)) and pr.is_active;
  if target is null then raise exception 'No active account with this email'; end if;
  insert into public.access_grants (user_id, role, project_id, house_id, room_id, created_by)
  values (target, new_role, p, h, r, auth.uid())
  on conflict (user_id, project_id, house_id, room_id) do update set role = excluded.role;
end;
$$;


ALTER FUNCTION "public"."grant_access"("target_email" "text", "new_role" "text", "p" "uuid", "h" "uuid", "r" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."guard_profile"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
  if not public.is_admin() and new.is_active is distinct from old.is_active then
    raise exception 'Only admins change the active state' using errcode = '42501';
  end if;
  return new;
end;
$$;


ALTER FUNCTION "public"."guard_profile"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."guard_responsible"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare allowed boolean;
begin
  if new.responsible_id is not distinct from old.responsible_id then return new; end if;
  -- separate branches: PL/pgSQL would otherwise resolve new.house_id on tables without it
  if tg_table_name = 'projects' then
    allowed := public.is_admin();
  elsif tg_table_name = 'houses' then
    allowed := public.project_level(new.project_id) >= 3;
  else
    allowed := public.scope_level(new.project_id, new.house_id, null) >= 3;
  end if;
  if not allowed then
    raise exception 'Not allowed to change the responsible person' using errcode = '42501';
  end if;
  return new;
end;
$$;


ALTER FUNCTION "public"."guard_responsible"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."handle_new_user"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
  insert into public.profiles (user_id, display_name)
  values (new.id, coalesce(nullif(trim(new.raw_user_meta_data->>'display_name'), ''), split_part(new.email, '@', 1)));
  return new;
end;
$$;


ALTER FUNCTION "public"."handle_new_user"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."house_visible"("p" "uuid", "h" "uuid") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select public.scope_level(p, h, null) > 0 or (public.is_active_user() and (
    exists (select 1 from public.access_grants where user_id = auth.uid() and house_id = h)
    or exists (select 1 from public.rooms where house_id = h and responsible_id = auth.uid())
  ));
$$;


ALTER FUNCTION "public"."house_visible"("p" "uuid", "h" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."is_active_user"() RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_active);
$$;


ALTER FUNCTION "public"."is_active_user"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."is_admin"() RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select public.is_active_user() and exists (select 1 from public.admins where user_id = auth.uid());
$$;


ALTER FUNCTION "public"."is_admin"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."is_comment_file"("path" "text") RETURNS boolean
    LANGUAGE "sql" IMMUTABLE
    SET "search_path" TO ''
    AS $_$
  select path ~ '(^|/)comment-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|m4a)$';
$_$;


ALTER FUNCTION "public"."is_comment_file"("path" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."prepare_comment"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
  if new.parent_id is not null and not exists (
    select 1 from public.comments c
    where c.id = new.parent_id and c.project_id = new.project_id
      and c.house_id is not distinct from new.house_id and c.room_id is not distinct from new.room_id
  ) then
    raise exception 'A reply must belong to the same project, house or room as its parent';
  end if;
  new.author_id := coalesce(auth.uid(), new.author_id);
  new.created_at := now();
  new.is_hidden := false;
  new.hidden_by := null;
  new.hidden_at := null;
  return new;
end;
$$;


ALTER FUNCTION "public"."prepare_comment"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."project_level"("p" "uuid") RETURNS integer
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select public.scope_level(p, null, null);
$$;


ALTER FUNCTION "public"."project_level"("p" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."project_visible"("p" "uuid") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select public.project_level(p) > 0 or (public.is_active_user() and (
    exists (select 1 from public.access_grants where user_id = auth.uid() and project_id = p)
    or exists (select 1 from public.houses where project_id = p and responsible_id = auth.uid())
    or exists (select 1 from public.rooms  where project_id = p and responsible_id = auth.uid())
  ));
$$;


ALTER FUNCTION "public"."project_visible"("p" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."revoke_access"("grant_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
  delete from public.access_grants g
  where g.id = grant_id and public.scope_level(g.project_id, g.house_id, g.room_id) >= 3;
  if not found then raise exception 'Grant unavailable or access denied' using errcode = '42501'; end if;
end;
$$;


ALTER FUNCTION "public"."revoke_access"("grant_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."rls_auto_enable"() RETURNS "event_trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'pg_catalog'
    AS $$
DECLARE
  cmd record;
  tbl name;
BEGIN
  FOR cmd IN
    SELECT *
    FROM pg_event_trigger_ddl_commands()
    WHERE command_tag IN ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
      AND object_type IN ('table','partitioned table')
  LOOP
     IF cmd.schema_name IS NOT NULL AND cmd.schema_name IN ('public') AND cmd.schema_name NOT IN ('pg_catalog','information_schema') AND cmd.schema_name NOT LIKE 'pg_toast%' AND cmd.schema_name NOT LIKE 'pg_temp%' THEN
      BEGIN
        SELECT c.relname INTO tbl FROM pg_catalog.pg_class c WHERE c.oid = cmd.objid;
        EXECUTE format('alter table if exists %I.%I enable row level security', cmd.schema_name, tbl);
        RAISE LOG 'rls_auto_enable: enabled RLS on %', cmd.object_identity;
      EXCEPTION
        WHEN OTHERS THEN
          RAISE LOG 'rls_auto_enable: failed to enable RLS on %', cmd.object_identity;
      END;
     ELSE
        RAISE LOG 'rls_auto_enable: skip % (either system schema or not in enforced list: %.)', cmd.object_identity, cmd.schema_name;
     END IF;
  END LOOP;
END;
$$;


ALTER FUNCTION "public"."rls_auto_enable"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."scope_level"("p" "uuid", "h" "uuid", "r" "uuid") RETURNS integer
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select case
    when not public.is_active_user() then 0
    when public.is_admin() then 4
    when exists (select 1 from public.projects where id = p and responsible_id = auth.uid())
      or exists (select 1 from public.houses   where id = h and responsible_id = auth.uid())
      or exists (select 1 from public.rooms    where id = r and responsible_id = auth.uid()) then 3
    else coalesce((
      select max(case g.role when 'member' then 2 else 1 end)
      from public.access_grants g
      where g.user_id = auth.uid() and g.project_id = p
        and (g.house_id is null or g.house_id = h)   -- project grant covers its houses
        and (g.room_id  is null or g.room_id  = r)   -- house grant covers its rooms
    ), 0)
  end;
$$;


ALTER FUNCTION "public"."scope_level"("p" "uuid", "h" "uuid", "r" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."set_comment_hidden"("comment" "uuid", "hidden" boolean) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
  if not public.is_admin() then raise exception 'Admin access required' using errcode = '42501'; end if;
  update public.comments set is_hidden = hidden,
    hidden_by = case when hidden then auth.uid() end,
    hidden_at = case when hidden then now() end
  where id = comment;
  if not found then raise exception 'Comment not found'; end if;
end;
$$;


ALTER FUNCTION "public"."set_comment_hidden"("comment" "uuid", "hidden" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."set_creator"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
  new.created_by := coalesce(auth.uid(), new.created_by);
  new.created_at := now();
  new.responsible_id := coalesce(new.responsible_id, new.created_by);
  return new;
end;
$$;


ALTER FUNCTION "public"."set_creator"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."storage_can_delete"("path" "text") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select s.p is not null and (
    public.scope_level(s.p, s.h, s.r) >= 3
    or (public.is_comment_file(path) and exists (
      select 1 from public.comments c
      where c.author_id = auth.uid() and (c.image_path = path or c.audio_path = path)))
  )
  from public.storage_scope(path) s;
$$;


ALTER FUNCTION "public"."storage_can_delete"("path" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."storage_can_read"("path" "text") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select s.p is not null and case
    when s.r is not null then public.scope_level(s.p, s.h, s.r) >= 1
    when s.h is not null then public.house_visible(s.p, s.h)
    else public.project_visible(s.p)
  end
  from public.storage_scope(path) s;
$$;


ALTER FUNCTION "public"."storage_can_read"("path" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."storage_can_write"("path" "text") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select s.p is not null and public.scope_level(s.p, s.h, s.r) >= case
    when public.is_comment_file(path) then 1
    when s.r is not null then 2
    else 3
  end
  from public.storage_scope(path) s;
$$;


ALTER FUNCTION "public"."storage_can_write"("path" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."storage_scope"("path" "text", OUT "p" "uuid", OUT "h" "uuid", OUT "r" "uuid") RETURNS "record"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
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


ALTER FUNCTION "public"."storage_scope"("path" "text", OUT "p" "uuid", OUT "h" "uuid", OUT "r" "uuid") OWNER TO "postgres";

SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."access_grants" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "role" "text" NOT NULL,
    "project_id" "uuid" NOT NULL,
    "house_id" "uuid",
    "room_id" "uuid",
    "created_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "access_grants_check" CHECK ((("room_id" IS NULL) OR ("house_id" IS NOT NULL))),
    CONSTRAINT "access_grants_role_check" CHECK (("role" = ANY (ARRAY['member'::"text", 'external'::"text"])))
);


ALTER TABLE "public"."access_grants" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."admins" (
    "user_id" "uuid" NOT NULL
);


ALTER TABLE "public"."admins" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."comments" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "author_id" "uuid" NOT NULL,
    "project_id" "uuid" NOT NULL,
    "house_id" "uuid",
    "room_id" "uuid",
    "parent_id" "uuid",
    "body" "text",
    "image_path" "text",
    "audio_path" "text",
    "is_hidden" boolean DEFAULT false NOT NULL,
    "hidden_by" "uuid",
    "hidden_at" timestamp with time zone,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "comments_body_check" CHECK ((("body" IS NULL) OR (("length"(TRIM(BOTH FROM "body")) >= 1) AND ("length"(TRIM(BOTH FROM "body")) <= 2000)))),
    CONSTRAINT "comments_check" CHECK ((("room_id" IS NULL) OR ("house_id" IS NOT NULL))),
    CONSTRAINT "comments_check1" CHECK ((("body" IS NOT NULL) OR ("image_path" IS NOT NULL) OR ("audio_path" IS NOT NULL))),
    CONSTRAINT "comments_check2" CHECK (("is_hidden" OR (("hidden_by" IS NULL) AND ("hidden_at" IS NULL))))
);


ALTER TABLE "public"."comments" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."houses" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "project_id" "uuid" NOT NULL,
    "name" "text" NOT NULL,
    "responsible_id" "uuid" NOT NULL,
    "created_by" "uuid" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "description" "text",
    CONSTRAINT "houses_name_check" CHECK ((("length"(TRIM(BOTH FROM "name")) >= 1) AND ("length"(TRIM(BOTH FROM "name")) <= 120)))
);


ALTER TABLE "public"."houses" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."profiles" (
    "user_id" "uuid" NOT NULL,
    "display_name" "text" NOT NULL,
    "is_active" boolean DEFAULT true NOT NULL,
    "created_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "profiles_display_name_check" CHECK ((("length"(TRIM(BOTH FROM "display_name")) >= 1) AND ("length"(TRIM(BOTH FROM "display_name")) <= 80)))
);


ALTER TABLE "public"."profiles" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."projects" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "name" "text" NOT NULL,
    "responsible_id" "uuid" NOT NULL,
    "created_by" "uuid" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "description" "text",
    CONSTRAINT "projects_name_check" CHECK ((("length"(TRIM(BOTH FROM "name")) >= 1) AND ("length"(TRIM(BOTH FROM "name")) <= 120)))
);


ALTER TABLE "public"."projects" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."rooms" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "house_id" "uuid" NOT NULL,
    "project_id" "uuid" NOT NULL,
    "name" "text" NOT NULL,
    "height" numeric(6,2),
    "length" numeric(6,2),
    "width" numeric(6,2),
    "area" numeric(10,2) GENERATED ALWAYS AS (("length" * "width")) STORED,
    "status" "text" DEFAULT 'planned'::"text" NOT NULL,
    "responsible_id" "uuid" NOT NULL,
    "created_by" "uuid" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "changes_count" integer DEFAULT 0,
    "description" "text",
    CONSTRAINT "rooms_height_check" CHECK (("height" > (0)::numeric)),
    CONSTRAINT "rooms_length_check" CHECK (("length" > (0)::numeric)),
    CONSTRAINT "rooms_name_check" CHECK ((("length"(TRIM(BOTH FROM "name")) >= 1) AND ("length"(TRIM(BOTH FROM "name")) <= 120))),
    CONSTRAINT "rooms_status_check" CHECK (("status" = ANY (ARRAY['planned'::"text", 'in_progress'::"text", 'built'::"text"]))),
    CONSTRAINT "rooms_width_check" CHECK (("width" > (0)::numeric))
);


ALTER TABLE "public"."rooms" OWNER TO "postgres";


ALTER TABLE ONLY "public"."access_grants"
    ADD CONSTRAINT "access_grants_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."access_grants"
    ADD CONSTRAINT "access_grants_user_id_project_id_house_id_room_id_key" UNIQUE NULLS NOT DISTINCT ("user_id", "project_id", "house_id", "room_id");



ALTER TABLE ONLY "public"."admins"
    ADD CONSTRAINT "admins_pkey" PRIMARY KEY ("user_id");



ALTER TABLE ONLY "public"."comments"
    ADD CONSTRAINT "comments_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."houses"
    ADD CONSTRAINT "houses_id_project_id_key" UNIQUE ("id", "project_id");



ALTER TABLE ONLY "public"."houses"
    ADD CONSTRAINT "houses_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_pkey" PRIMARY KEY ("user_id");



ALTER TABLE ONLY "public"."projects"
    ADD CONSTRAINT "projects_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."rooms"
    ADD CONSTRAINT "rooms_id_house_id_key" UNIQUE ("id", "house_id");



ALTER TABLE ONLY "public"."rooms"
    ADD CONSTRAINT "rooms_pkey" PRIMARY KEY ("id");



CREATE INDEX "access_grants_user_id_project_id_idx" ON "public"."access_grants" USING "btree" ("user_id", "project_id");



CREATE INDEX "comments_parent_id_idx" ON "public"."comments" USING "btree" ("parent_id");



CREATE INDEX "comments_project_id_house_id_room_id_created_at_idx" ON "public"."comments" USING "btree" ("project_id", "house_id", "room_id", "created_at");



CREATE INDEX "houses_project_id_idx" ON "public"."houses" USING "btree" ("project_id");



CREATE INDEX "rooms_house_id_idx" ON "public"."rooms" USING "btree" ("house_id");



CREATE INDEX "rooms_project_id_idx" ON "public"."rooms" USING "btree" ("project_id");



CREATE OR REPLACE TRIGGER "comments_prepare" BEFORE INSERT ON "public"."comments" FOR EACH ROW EXECUTE FUNCTION "public"."prepare_comment"();



CREATE OR REPLACE TRIGGER "houses_creator" BEFORE INSERT ON "public"."houses" FOR EACH ROW EXECUTE FUNCTION "public"."set_creator"();



CREATE OR REPLACE TRIGGER "houses_guard" BEFORE UPDATE ON "public"."houses" FOR EACH ROW EXECUTE FUNCTION "public"."guard_responsible"();



CREATE OR REPLACE TRIGGER "profiles_guard" BEFORE UPDATE ON "public"."profiles" FOR EACH ROW EXECUTE FUNCTION "public"."guard_profile"();



CREATE OR REPLACE TRIGGER "projects_creator" BEFORE INSERT ON "public"."projects" FOR EACH ROW EXECUTE FUNCTION "public"."set_creator"();



CREATE OR REPLACE TRIGGER "projects_guard" BEFORE UPDATE ON "public"."projects" FOR EACH ROW EXECUTE FUNCTION "public"."guard_responsible"();



CREATE OR REPLACE TRIGGER "rooms_creator" BEFORE INSERT ON "public"."rooms" FOR EACH ROW EXECUTE FUNCTION "public"."set_creator"();



CREATE OR REPLACE TRIGGER "rooms_guard" BEFORE UPDATE ON "public"."rooms" FOR EACH ROW EXECUTE FUNCTION "public"."guard_responsible"();



ALTER TABLE ONLY "public"."access_grants"
    ADD CONSTRAINT "access_grants_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."profiles"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."access_grants"
    ADD CONSTRAINT "access_grants_house_id_project_id_fkey" FOREIGN KEY ("house_id", "project_id") REFERENCES "public"."houses"("id", "project_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."access_grants"
    ADD CONSTRAINT "access_grants_project_id_fkey" FOREIGN KEY ("project_id") REFERENCES "public"."projects"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."access_grants"
    ADD CONSTRAINT "access_grants_room_id_house_id_fkey" FOREIGN KEY ("room_id", "house_id") REFERENCES "public"."rooms"("id", "house_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."access_grants"
    ADD CONSTRAINT "access_grants_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."profiles"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."admins"
    ADD CONSTRAINT "admins_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."profiles"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."comments"
    ADD CONSTRAINT "comments_author_id_fkey" FOREIGN KEY ("author_id") REFERENCES "public"."profiles"("user_id");



ALTER TABLE ONLY "public"."comments"
    ADD CONSTRAINT "comments_hidden_by_fkey" FOREIGN KEY ("hidden_by") REFERENCES "public"."profiles"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."comments"
    ADD CONSTRAINT "comments_house_id_project_id_fkey" FOREIGN KEY ("house_id", "project_id") REFERENCES "public"."houses"("id", "project_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."comments"
    ADD CONSTRAINT "comments_parent_id_fkey" FOREIGN KEY ("parent_id") REFERENCES "public"."comments"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."comments"
    ADD CONSTRAINT "comments_project_id_fkey" FOREIGN KEY ("project_id") REFERENCES "public"."projects"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."comments"
    ADD CONSTRAINT "comments_room_id_house_id_fkey" FOREIGN KEY ("room_id", "house_id") REFERENCES "public"."rooms"("id", "house_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."houses"
    ADD CONSTRAINT "houses_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."profiles"("user_id");



ALTER TABLE ONLY "public"."houses"
    ADD CONSTRAINT "houses_project_id_fkey" FOREIGN KEY ("project_id") REFERENCES "public"."projects"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."houses"
    ADD CONSTRAINT "houses_responsible_id_fkey" FOREIGN KEY ("responsible_id") REFERENCES "public"."profiles"("user_id");



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."profiles"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."projects"
    ADD CONSTRAINT "projects_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."profiles"("user_id");



ALTER TABLE ONLY "public"."projects"
    ADD CONSTRAINT "projects_responsible_id_fkey" FOREIGN KEY ("responsible_id") REFERENCES "public"."profiles"("user_id");



ALTER TABLE ONLY "public"."rooms"
    ADD CONSTRAINT "rooms_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."profiles"("user_id");



ALTER TABLE ONLY "public"."rooms"
    ADD CONSTRAINT "rooms_house_id_project_id_fkey" FOREIGN KEY ("house_id", "project_id") REFERENCES "public"."houses"("id", "project_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."rooms"
    ADD CONSTRAINT "rooms_responsible_id_fkey" FOREIGN KEY ("responsible_id") REFERENCES "public"."profiles"("user_id");



ALTER TABLE "public"."access_grants" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."admins" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "comment_delete" ON "public"."comments" FOR DELETE TO "authenticated" USING (((("author_id" = "auth"."uid"()) AND ("public"."scope_level"("project_id", "house_id", "room_id") >= 1)) OR ("public"."scope_level"("project_id", "house_id", "room_id") >= 3)));



CREATE POLICY "comment_insert" ON "public"."comments" FOR INSERT TO "authenticated" WITH CHECK (("public"."scope_level"("project_id", "house_id", "room_id") >= 1));



CREATE POLICY "comment_read" ON "public"."comments" FOR SELECT TO "authenticated" USING ((("public"."scope_level"("project_id", "house_id", "room_id") >= 1) AND ((NOT "is_hidden") OR "public"."is_admin"())));



ALTER TABLE "public"."comments" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "grant_read" ON "public"."access_grants" FOR SELECT TO "authenticated" USING ((("user_id" = "auth"."uid"()) OR ("public"."scope_level"("project_id", "house_id", "room_id") >= 3)));



CREATE POLICY "house_delete" ON "public"."houses" FOR DELETE TO "authenticated" USING (("public"."scope_level"("project_id", "id", NULL::"uuid") >= 3));



CREATE POLICY "house_insert" ON "public"."houses" FOR INSERT TO "authenticated" WITH CHECK (("public"."project_level"("project_id") >= 3));



CREATE POLICY "house_read" ON "public"."houses" FOR SELECT TO "authenticated" USING (("public"."is_active_user"() AND (("responsible_id" = "auth"."uid"()) OR "public"."house_visible"("project_id", "id"))));



CREATE POLICY "house_update" ON "public"."houses" FOR UPDATE TO "authenticated" USING (("public"."scope_level"("project_id", "id", NULL::"uuid") >= 3)) WITH CHECK (("public"."scope_level"("project_id", "id", NULL::"uuid") >= 3));



ALTER TABLE "public"."houses" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "profile_read" ON "public"."profiles" FOR SELECT TO "authenticated" USING (true);



CREATE POLICY "profile_update" ON "public"."profiles" FOR UPDATE TO "authenticated" USING ((("user_id" = "auth"."uid"()) OR "public"."is_admin"())) WITH CHECK ((("user_id" = "auth"."uid"()) OR "public"."is_admin"()));



ALTER TABLE "public"."profiles" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "project_delete" ON "public"."projects" FOR DELETE TO "authenticated" USING (("public"."project_level"("id") >= 3));



CREATE POLICY "project_insert" ON "public"."projects" FOR INSERT TO "authenticated" WITH CHECK ("public"."is_active_user"());



CREATE POLICY "project_read" ON "public"."projects" FOR SELECT TO "authenticated" USING (("public"."is_active_user"() AND (("responsible_id" = "auth"."uid"()) OR "public"."project_visible"("id"))));



CREATE POLICY "project_update" ON "public"."projects" FOR UPDATE TO "authenticated" USING (("public"."project_level"("id") >= 3)) WITH CHECK (("public"."project_level"("id") >= 3));



ALTER TABLE "public"."projects" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "room_delete" ON "public"."rooms" FOR DELETE TO "authenticated" USING (("public"."scope_level"("project_id", "house_id", "id") >= 3));



CREATE POLICY "room_insert" ON "public"."rooms" FOR INSERT TO "authenticated" WITH CHECK (("public"."scope_level"("project_id", "house_id", NULL::"uuid") >= 2));



CREATE POLICY "room_read" ON "public"."rooms" FOR SELECT TO "authenticated" USING (("public"."is_active_user"() AND (("responsible_id" = "auth"."uid"()) OR ("public"."scope_level"("project_id", "house_id", "id") >= 1))));



CREATE POLICY "room_update" ON "public"."rooms" FOR UPDATE TO "authenticated" USING (("public"."scope_level"("project_id", "house_id", "id") >= 2)) WITH CHECK (("public"."scope_level"("project_id", "house_id", "id") >= 2));



ALTER TABLE "public"."rooms" ENABLE ROW LEVEL SECURITY;


GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";



REVOKE ALL ON FUNCTION "public"."grant_access"("target_email" "text", "new_role" "text", "p" "uuid", "h" "uuid", "r" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."grant_access"("target_email" "text", "new_role" "text", "p" "uuid", "h" "uuid", "r" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."grant_access"("target_email" "text", "new_role" "text", "p" "uuid", "h" "uuid", "r" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."guard_profile"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."guard_profile"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."guard_profile"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."guard_responsible"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."guard_responsible"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."guard_responsible"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."handle_new_user"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."handle_new_user"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."handle_new_user"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."house_visible"("p" "uuid", "h" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."house_visible"("p" "uuid", "h" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."house_visible"("p" "uuid", "h" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."is_active_user"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."is_active_user"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."is_active_user"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."is_admin"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."is_admin"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."is_admin"() TO "service_role";



GRANT ALL ON FUNCTION "public"."is_comment_file"("path" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."is_comment_file"("path" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."is_comment_file"("path" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."prepare_comment"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."prepare_comment"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."prepare_comment"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."project_level"("p" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."project_level"("p" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."project_level"("p" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."project_visible"("p" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."project_visible"("p" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."project_visible"("p" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."revoke_access"("grant_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."revoke_access"("grant_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."revoke_access"("grant_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."rls_auto_enable"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."rls_auto_enable"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."scope_level"("p" "uuid", "h" "uuid", "r" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."scope_level"("p" "uuid", "h" "uuid", "r" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."scope_level"("p" "uuid", "h" "uuid", "r" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."set_comment_hidden"("comment" "uuid", "hidden" boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_comment_hidden"("comment" "uuid", "hidden" boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_comment_hidden"("comment" "uuid", "hidden" boolean) TO "service_role";



REVOKE ALL ON FUNCTION "public"."set_creator"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_creator"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_creator"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."storage_can_delete"("path" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."storage_can_delete"("path" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."storage_can_delete"("path" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."storage_can_read"("path" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."storage_can_read"("path" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."storage_can_read"("path" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."storage_can_write"("path" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."storage_can_write"("path" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."storage_can_write"("path" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."storage_scope"("path" "text", OUT "p" "uuid", OUT "h" "uuid", OUT "r" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."storage_scope"("path" "text", OUT "p" "uuid", OUT "h" "uuid", OUT "r" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."storage_scope"("path" "text", OUT "p" "uuid", OUT "h" "uuid", OUT "r" "uuid") TO "service_role";



GRANT ALL ON TABLE "public"."access_grants" TO "service_role";
GRANT SELECT ON TABLE "public"."access_grants" TO "authenticated";



GRANT ALL ON TABLE "public"."admins" TO "service_role";



GRANT ALL ON TABLE "public"."comments" TO "service_role";
GRANT SELECT,INSERT,DELETE ON TABLE "public"."comments" TO "authenticated";



GRANT ALL ON TABLE "public"."houses" TO "service_role";
GRANT SELECT,INSERT,DELETE ON TABLE "public"."houses" TO "authenticated";



GRANT UPDATE("name") ON TABLE "public"."houses" TO "authenticated";



GRANT UPDATE("responsible_id") ON TABLE "public"."houses" TO "authenticated";



GRANT UPDATE("description") ON TABLE "public"."houses" TO "authenticated";



GRANT ALL ON TABLE "public"."profiles" TO "service_role";
GRANT SELECT ON TABLE "public"."profiles" TO "authenticated";



GRANT UPDATE("display_name") ON TABLE "public"."profiles" TO "authenticated";



GRANT UPDATE("is_active") ON TABLE "public"."profiles" TO "authenticated";



GRANT ALL ON TABLE "public"."projects" TO "service_role";
GRANT SELECT,INSERT,DELETE ON TABLE "public"."projects" TO "authenticated";



GRANT UPDATE("name") ON TABLE "public"."projects" TO "authenticated";



GRANT UPDATE("responsible_id") ON TABLE "public"."projects" TO "authenticated";



GRANT UPDATE("description") ON TABLE "public"."projects" TO "authenticated";



GRANT ALL ON TABLE "public"."rooms" TO "service_role";
GRANT SELECT,INSERT,DELETE ON TABLE "public"."rooms" TO "authenticated";



GRANT UPDATE("name") ON TABLE "public"."rooms" TO "authenticated";



GRANT UPDATE("height") ON TABLE "public"."rooms" TO "authenticated";



GRANT UPDATE("length") ON TABLE "public"."rooms" TO "authenticated";



GRANT UPDATE("width") ON TABLE "public"."rooms" TO "authenticated";



GRANT UPDATE("status") ON TABLE "public"."rooms" TO "authenticated";



GRANT UPDATE("responsible_id") ON TABLE "public"."rooms" TO "authenticated";



GRANT UPDATE("changes_count") ON TABLE "public"."rooms" TO "authenticated";



GRANT UPDATE("description") ON TABLE "public"."rooms" TO "authenticated";



ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";









-- The trigger that creates a profile for every new account sits on auth.users, which the dump of the public
-- schema leaves out (from pg_trigger on the hosted project).
CREATE OR REPLACE TRIGGER on_auth_user_created AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();
