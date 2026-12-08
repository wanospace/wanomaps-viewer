-- Phase 05 S1: multi-area foundation shared by the phone app and the WebGIS.
-- Additive: profiles and its policies are untouched. Every row belongs to a workspace; in Phase 05 each
-- member has one personal workspace (owner). Membership roles exist so Phase 07 can add organisations
-- without reshaping tables. Large GIS data (WMP packages, big layers) stay files in Storage; rows hold
-- metadata, boundaries and field records. Geometry: SRID 4326; areas and lengths on the ellipsoid.

create extension if not exists postgis with schema extensions;

-- ---------------------------------------------------------------- workspaces and membership

create table public.workspaces (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 120),
  -- personal workspace goes with its owner's account (Google Play account deletion)
  -- shortcut: shared workspaces would need an ownership hand-over before this cascade, Phase 07
  created_by uuid references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.workspace_members (
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null check (role in ('owner', 'editor', 'viewer')),
  created_at timestamptz not null default now(),
  primary key (workspace_id, user_id)
);
create index workspace_members_user on public.workspace_members (user_id);

-- the single membership check used by every policy (table and storage)
create function public.is_member(ws uuid, min_role text default 'viewer') returns boolean
  language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.workspace_members m
    where m.workspace_id = ws and m.user_id = (select auth.uid())
      and case min_role
            when 'viewer' then true
            when 'editor' then m.role in ('editor', 'owner')
            when 'owner' then m.role = 'owner'
            else false
          end
  );
$$;
revoke all on function public.is_member(uuid, text) from public, anon;
grant execute on function public.is_member(uuid, text) to authenticated;

-- a personal workspace for every new member, next to the profile row
create function public.handle_new_workspace() returns trigger
  language plpgsql security definer set search_path = '' as $$
declare
  ws uuid;
begin
  insert into public.workspaces (name, created_by) values ('My workspace', new.id) returning id into ws;
  insert into public.workspace_members (workspace_id, user_id, role) values (ws, new.id, 'owner');
  return new;
end;
$$;
revoke all on function public.handle_new_workspace() from public, anon, authenticated;
create trigger on_auth_user_created_workspace after insert on auth.users
  for each row execute function public.handle_new_workspace();

-- members who signed up before this migration
insert into public.workspaces (name, created_by)
  select 'My workspace', u.id from auth.users u
  where not exists (select 1 from public.workspace_members m where m.user_id = u.id);
insert into public.workspace_members (workspace_id, user_id, role)
  select w.id, w.created_by, 'owner' from public.workspaces w
  where not exists (select 1 from public.workspace_members m where m.workspace_id = w.id);

-- ---------------------------------------------------------------- areas

create table public.area_categories (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid references public.workspaces (id) on delete cascade, -- null = built-in
  key text,                                                               -- built-ins: translated by clients
  name text not null check (char_length(name) between 1 and 60),
  sort integer not null default 100,
  unique nulls not distinct (workspace_id, name)
);
insert into public.area_categories (key, name, sort) values
  ('plantation', 'Plantation', 10), ('forestry', 'Forestry', 20), ('mining', 'Mining', 30),
  ('agriculture', 'Agriculture', 40), ('conservation', 'Conservation', 50),
  ('infrastructure', 'Infrastructure', 60), ('custom', 'Custom', 90);

create table public.areas (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  name text not null check (char_length(name) between 1 and 200),
  description text not null default '' check (char_length(description) <= 4000),
  category_id uuid references public.area_categories (id) on delete set null,
  boundary extensions.geometry(Geometry, 4326) not null, -- polygon or multipolygon, checked below
  boundary_source text not null default 'drawn'
    check (boundary_source in ('drawn', 'geojson', 'kml', 'kmz', 'shapefile', 'gpx', 'wmp-feature', 'other')),
  source_crs text not null default 'EPSG:4326',
  source_attributes jsonb not null default '{}',
  location jsonb not null default '{}', -- free keys (country, province, regency…); nothing hardcoded
  area_m2 double precision,             -- set by the server from the boundary
  perimeter_m double precision,
  vertex_count integer,
  version integer not null default 1,
  created_by uuid default auth.uid() references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  archived_at timestamptz
);
create index areas_workspace on public.areas (workspace_id);
create index areas_boundary on public.areas using gist (boundary);

create table public.area_boundary_versions (
  id bigint generated always as identity primary key,
  area_id uuid not null references public.areas (id) on delete cascade,
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  version integer not null,
  boundary extensions.geometry(Geometry, 4326) not null,
  boundary_source text not null,
  source_crs text not null,
  area_m2 double precision,
  saved_by uuid,
  saved_at timestamptz not null default now(),
  unique (area_id, version)
);

-- Read-only check for clients before saving: never changes the geometry.
create function public.validate_boundary(g extensions.geometry) returns jsonb
  language plpgsql immutable set search_path = extensions, pg_temp as $$
declare
  d record;
begin
  if g is null or st_isempty(g) then
    return jsonb_build_object('valid', false, 'reason', 'Empty geometry');
  end if;
  if st_srid(g) <> 4326 then
    return jsonb_build_object('valid', false, 'reason', format('Coordinates must be WGS 84 (EPSG:4326), got SRID %s', st_srid(g)));
  end if;
  if geometrytype(g) not in ('POLYGON', 'MULTIPOLYGON') then
    return jsonb_build_object('valid', false, 'reason', format('A boundary must be a polygon, got %s', lower(geometrytype(g))));
  end if;
  d := st_isvaliddetail(g);
  if not d.valid then
    return jsonb_build_object('valid', false, 'reason', d.reason,
      'location', case when d.location is null then null else st_asgeojson(d.location)::jsonb end);
  end if;
  return jsonb_build_object('valid', true,
    'area_m2', st_area(g::geography), 'perimeter_m', st_perimeter(g::geography), 'vertices', st_npoints(g));
end;
$$;
grant execute on function public.validate_boundary(extensions.geometry) to authenticated;

-- Server is the judge: invalid boundaries are rejected with the reason, never repaired silently.
create function public.areas_before_write() returns trigger
  language plpgsql set search_path = extensions, pg_temp as $$
declare
  v jsonb;
begin
  if tg_op = 'INSERT' or new.boundary is distinct from old.boundary then
    v := public.validate_boundary(new.boundary);
    if not (v ->> 'valid')::boolean then
      raise exception 'invalid boundary: %', v ->> 'reason'
        using errcode = '22023', detail = coalesce(v ->> 'location', '');
    end if;
    new.area_m2 := (v ->> 'area_m2')::double precision;
    new.perimeter_m := (v ->> 'perimeter_m')::double precision;
    new.vertex_count := (v ->> 'vertices')::integer;
    if tg_op = 'UPDATE' then
      new.version := old.version + 1;
    end if;
  end if;
  if tg_op = 'UPDATE' then
    new.workspace_id := old.workspace_id; -- an area never moves to another workspace
    new.created_by := old.created_by;
    new.created_at := old.created_at;
  end if;
  new.updated_at := now();
  return new;
end;
$$;
revoke all on function public.areas_before_write() from public, anon, authenticated;
create trigger areas_before_write before insert or update on public.areas
  for each row execute function public.areas_before_write();

-- the old boundary is kept on every edit (written by the server, not by clients)
create function public.areas_keep_version() returns trigger
  language plpgsql security definer set search_path = '' as $$
begin
  insert into public.area_boundary_versions (area_id, workspace_id, version, boundary, boundary_source, source_crs, area_m2, saved_by)
  values (old.id, old.workspace_id, old.version, old.boundary, old.boundary_source, old.source_crs, old.area_m2, (select auth.uid()));
  return new;
end;
$$;
revoke all on function public.areas_keep_version() from public, anon, authenticated;
create trigger areas_keep_version after update of boundary on public.areas
  for each row when (old.boundary is distinct from new.boundary)
  execute function public.areas_keep_version();

-- Overlap warning: other visible areas of the workspace that a boundary overlaps (RLS applies).
create function public.area_overlaps(ws uuid, g extensions.geometry, exclude_area uuid default null)
  returns table (area_id uuid, name text, overlap_m2 double precision)
  language sql stable set search_path = extensions, pg_temp as $$
  select a.id, a.name, st_area(st_intersection(a.boundary, g)::geography)
  from public.areas a
  where a.workspace_id = ws and a.archived_at is null
    and (exclude_area is null or a.id <> exclude_area)
    and st_intersects(a.boundary, g) and not st_touches(a.boundary, g);
$$;
grant execute on function public.area_overlaps(uuid, extensions.geometry, uuid) to authenticated;

-- ---------------------------------------------------------------- projects, layers, records, files

create table public.projects (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  area_id uuid not null references public.areas (id) on delete cascade,
  name text not null check (char_length(name) between 1 and 200),
  description text not null default '',
  wmp_uid text,              -- manifest.uid: links the phone's local copy
  wmp_version text,
  manifest jsonb not null default '{}',
  storage_path text,         -- <workspace>/<area>/<file>.wmp in bucket "projects"; file stored unchanged
  size_bytes bigint check (size_bytes is null or size_bytes >= 0),
  sha256 text check (sha256 is null or sha256 ~ '^[0-9a-f]{64}$'),
  created_by uuid default auth.uid() references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  archived_at timestamptz
);
create index projects_area on public.projects (area_id);

create table public.layers (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  area_id uuid not null references public.areas (id) on delete cascade,
  project_id uuid references public.projects (id) on delete cascade,
  name text not null check (char_length(name) between 1 and 200),
  kind text not null check (kind in ('wmp-layer', 'geojson', 'pmtiles', 'raster-xyz', 'vector-xyz')),
  source text,               -- storage path or https URL
  style jsonb not null default '{}', -- MapLibre style layers, same spec as the phone
  sort_order integer not null default 0,
  visible boolean not null default true,
  opacity real not null default 1 check (opacity between 0 and 1),
  metadata jsonb not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index layers_area on public.layers (area_id);

create table public.field_records (
  id uuid primary key,       -- made on the phone: re-sending the same record is an idempotent upsert
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  area_id uuid not null references public.areas (id) on delete cascade,
  project_id uuid references public.projects (id) on delete set null,
  kind text not null check (kind in ('marker', 'line', 'polygon', 'track', 'photo')),
  geom extensions.geometry(Geometry, 4326) not null,
  props jsonb not null default '{}',
  captured_at timestamptz not null,
  device_id text,
  created_by uuid default auth.uid() references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz     -- soft delete, so other devices learn about it
);
create index field_records_area_updated on public.field_records (area_id, updated_at);
create index field_records_geom on public.field_records using gist (geom);

create table public.attachments (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  area_id uuid not null references public.areas (id) on delete cascade,
  owner_table text not null check (owner_table in ('areas', 'projects', 'field_records')),
  owner_id uuid not null,
  storage_path text not null, -- bucket "attachments"
  mime text,
  size_bytes bigint check (size_bytes is null or size_bytes >= 0),
  sha256 text check (sha256 is null or sha256 ~ '^[0-9a-f]{64}$'),
  created_by uuid default auth.uid() references auth.users (id) on delete set null,
  created_at timestamptz not null default now()
);
create index attachments_owner on public.attachments (owner_table, owner_id);

create table public.analysis_results (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  area_id uuid not null references public.areas (id) on delete cascade,
  kind text not null check (kind in ('area-report', 'fire-exposure', 'rainfall', 'terrain')),
  params jsonb not null default '{}',
  result jsonb not null,
  inputs jsonb not null,     -- provenance: source, window, retrieved_at, data kind per input
  computed_at timestamptz not null,
  computed_by uuid default auth.uid() references auth.users (id) on delete set null,
  created_at timestamptz not null default now()
);
create index analysis_results_area on public.analysis_results (area_id, computed_at desc);

-- Child rows take their workspace from their area (a client cannot pick it). The lookup runs as the
-- caller, so an area the caller cannot see gives null and the insert fails.
create function public.child_before_write() returns trigger
  language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and new.area_id is distinct from old.area_id then
    raise exception 'rows cannot move to another area' using errcode = '22023';
  end if;
  new.workspace_id := (select a.workspace_id from public.areas a where a.id = new.area_id);
  if tg_table_name in ('projects', 'layers', 'field_records') and tg_op = 'UPDATE' then
    new.updated_at := now();
  end if;
  return new;
end;
$$;
revoke all on function public.child_before_write() from public, anon, authenticated;
create trigger projects_before_write before insert or update on public.projects for each row execute function public.child_before_write();
create trigger layers_before_write before insert or update on public.layers for each row execute function public.child_before_write();
create trigger field_records_before_write before insert or update on public.field_records for each row execute function public.child_before_write();
create trigger attachments_before_write before insert or update on public.attachments for each row execute function public.child_before_write();
create trigger analysis_results_before_write before insert or update on public.analysis_results for each row execute function public.child_before_write();
create trigger workspaces_touch before update on public.workspaces for each row execute function public.touch_updated_at();

-- ---------------------------------------------------------------- activity history (append-only)

create table public.activity_log (
  id bigint generated always as identity primary key,
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  area_id uuid,              -- no foreign key: history outlives a deleted area
  actor uuid,
  action text not null,      -- insert / update / archive / restore / delete
  entity text not null,
  entity_id uuid,
  at timestamptz not null default now(),
  details jsonb not null default '{}'
);
create index activity_log_ws_at on public.activity_log (workspace_id, at desc);
create index activity_log_area_at on public.activity_log (area_id, at desc);

create function public.log_activity() returns trigger
  language plpgsql security definer set search_path = '' as $$
declare
  r jsonb := to_jsonb(coalesce(new, old));
  act text := lower(tg_op);
  ws uuid := (r ->> 'workspace_id')::uuid;
begin
  -- rows removed because their workspace (account) is being deleted leave no history
  if not exists (select 1 from public.workspaces w where w.id = ws) then
    return null;
  end if;
  if tg_op = 'UPDATE' and r ? 'archived_at' then
    if old.archived_at is null and new.archived_at is not null then act := 'archive';
    elsif old.archived_at is not null and new.archived_at is null then act := 'restore';
    end if;
  end if;
  insert into public.activity_log (workspace_id, area_id, actor, action, entity, entity_id, details)
  values (ws,
          case when tg_table_name = 'areas' then (r ->> 'id')::uuid else (r ->> 'area_id')::uuid end,
          (select auth.uid()), act, tg_table_name, (r ->> 'id')::uuid,
          jsonb_strip_nulls(jsonb_build_object('name', r ->> 'name', 'kind', r ->> 'kind')));
  return null;
end;
$$;
revoke all on function public.log_activity() from public, anon, authenticated;
create trigger areas_log after insert or update or delete on public.areas for each row execute function public.log_activity();
create trigger projects_log after insert or update or delete on public.projects for each row execute function public.log_activity();
create trigger layers_log after insert or update or delete on public.layers for each row execute function public.log_activity();
create trigger field_records_log after insert or update or delete on public.field_records for each row execute function public.log_activity();
create trigger attachments_log after insert or update or delete on public.attachments for each row execute function public.log_activity();
create trigger analysis_results_log after insert or delete on public.analysis_results for each row execute function public.log_activity();

-- ---------------------------------------------------------------- row level security

alter table public.workspaces enable row level security;
alter table public.workspace_members enable row level security;
alter table public.area_categories enable row level security;
alter table public.areas enable row level security;
alter table public.area_boundary_versions enable row level security;
alter table public.projects enable row level security;
alter table public.layers enable row level security;
alter table public.field_records enable row level security;
alter table public.attachments enable row level security;
alter table public.analysis_results enable row level security;
alter table public.activity_log enable row level security;

revoke all on public.workspaces, public.workspace_members, public.area_categories, public.areas,
  public.area_boundary_versions, public.projects, public.layers, public.field_records, public.attachments,
  public.analysis_results, public.activity_log from anon, authenticated;

grant select, update (name) on public.workspaces to authenticated;
grant select on public.workspace_members, public.area_boundary_versions, public.activity_log to authenticated;
grant select, insert, update, delete on public.area_categories, public.areas, public.projects, public.layers,
  public.field_records, public.attachments to authenticated;
grant select, insert, delete on public.analysis_results to authenticated;

create policy "members read workspace" on public.workspaces for select to authenticated using (public.is_member(id));
create policy "owners rename workspace" on public.workspaces for update to authenticated
  using (public.is_member(id, 'owner')) with check (public.is_member(id, 'owner'));
-- shortcut: membership is read-only until workspace sharing is built (Phase 07)
create policy "members read membership" on public.workspace_members for select to authenticated using (public.is_member(workspace_id));

create policy "read built-in and own categories" on public.area_categories for select to authenticated
  using (workspace_id is null or public.is_member(workspace_id));
create policy "editors add categories" on public.area_categories for insert to authenticated
  with check (workspace_id is not null and key is null and public.is_member(workspace_id, 'editor'));
create policy "editors change categories" on public.area_categories for update to authenticated
  using (workspace_id is not null and public.is_member(workspace_id, 'editor'))
  with check (workspace_id is not null and key is null and public.is_member(workspace_id, 'editor'));
create policy "editors remove categories" on public.area_categories for delete to authenticated
  using (workspace_id is not null and public.is_member(workspace_id, 'editor'));

create policy "members read areas" on public.areas for select to authenticated using (public.is_member(workspace_id));
create policy "editors add areas" on public.areas for insert to authenticated with check (public.is_member(workspace_id, 'editor'));
create policy "editors change areas" on public.areas for update to authenticated
  using (public.is_member(workspace_id, 'editor')) with check (public.is_member(workspace_id, 'editor'));
create policy "owners delete areas" on public.areas for delete to authenticated using (public.is_member(workspace_id, 'owner'));

create policy "members read boundary history" on public.area_boundary_versions for select to authenticated using (public.is_member(workspace_id));
create policy "members read activity" on public.activity_log for select to authenticated using (public.is_member(workspace_id));

create policy "members read projects" on public.projects for select to authenticated using (public.is_member(workspace_id));
create policy "editors add projects" on public.projects for insert to authenticated with check (public.is_member(workspace_id, 'editor'));
create policy "editors change projects" on public.projects for update to authenticated
  using (public.is_member(workspace_id, 'editor')) with check (public.is_member(workspace_id, 'editor'));
create policy "owners delete projects" on public.projects for delete to authenticated using (public.is_member(workspace_id, 'owner'));

create policy "members read layers" on public.layers for select to authenticated using (public.is_member(workspace_id));
create policy "editors add layers" on public.layers for insert to authenticated with check (public.is_member(workspace_id, 'editor'));
create policy "editors change layers" on public.layers for update to authenticated
  using (public.is_member(workspace_id, 'editor')) with check (public.is_member(workspace_id, 'editor'));
create policy "editors delete layers" on public.layers for delete to authenticated using (public.is_member(workspace_id, 'editor'));

create policy "members read records" on public.field_records for select to authenticated using (public.is_member(workspace_id));
create policy "editors add records" on public.field_records for insert to authenticated with check (public.is_member(workspace_id, 'editor'));
create policy "editors change records" on public.field_records for update to authenticated
  using (public.is_member(workspace_id, 'editor')) with check (public.is_member(workspace_id, 'editor'));
create policy "editors delete records" on public.field_records for delete to authenticated using (public.is_member(workspace_id, 'editor'));

create policy "members read attachments" on public.attachments for select to authenticated using (public.is_member(workspace_id));
create policy "editors add attachments" on public.attachments for insert to authenticated with check (public.is_member(workspace_id, 'editor'));
create policy "editors change attachments" on public.attachments for update to authenticated
  using (public.is_member(workspace_id, 'editor')) with check (public.is_member(workspace_id, 'editor'));
create policy "editors delete attachments" on public.attachments for delete to authenticated using (public.is_member(workspace_id, 'editor'));

create policy "members read results" on public.analysis_results for select to authenticated using (public.is_member(workspace_id));
create policy "editors save results" on public.analysis_results for insert to authenticated with check (public.is_member(workspace_id, 'editor'));
create policy "editors delete results" on public.analysis_results for delete to authenticated using (public.is_member(workspace_id, 'editor'));

-- ---------------------------------------------------------------- storage: private buckets per workspace

insert into storage.buckets (id, name, public) values ('projects', 'projects', false), ('attachments', 'attachments', false)
  on conflict (id) do nothing;

-- object paths start with the workspace id: <workspace>/<area>/<file>
create function public.workspace_of_path(object_name text) returns uuid
  language sql immutable set search_path = '' as $$
  select case when split_part(object_name, '/', 1) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              then split_part(object_name, '/', 1)::uuid end;
$$;
grant execute on function public.workspace_of_path(text) to authenticated;

create policy "members read workspace files" on storage.objects for select to authenticated
  using (bucket_id in ('projects', 'attachments') and public.is_member(public.workspace_of_path(name)));
create policy "editors upload workspace files" on storage.objects for insert to authenticated
  with check (bucket_id in ('projects', 'attachments') and public.is_member(public.workspace_of_path(name), 'editor'));
create policy "editors replace workspace files" on storage.objects for update to authenticated
  using (bucket_id in ('projects', 'attachments') and public.is_member(public.workspace_of_path(name), 'editor'))
  with check (bucket_id in ('projects', 'attachments') and public.is_member(public.workspace_of_path(name), 'editor'));
create policy "editors delete workspace files" on storage.objects for delete to authenticated
  using (bucket_id in ('projects', 'attachments') and public.is_member(public.workspace_of_path(name), 'editor'));
