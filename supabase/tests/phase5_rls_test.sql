-- Phase 05 S1 checks: two members must never see or change each other's data, boundaries are validated
-- by the server, history is kept. Run as the database owner (SQL editor or MCP execute_sql).
-- The block always ends with an exception, so every change it made is rolled back; the exception text
-- is the report ("PASS n / FAIL n" and one line per check).
do $test$
declare
  u1 uuid := gen_random_uuid();
  u2 uuid := gen_random_uuid();
  ws1 uuid; ws2 uuid; a1 uuid; a2 uuid; p1 uuid; n bigint; m float8; t text;
  report text := ''; pass int := 0; fail int := 0;
  sq text := 'SRID=4326;POLYGON((117 -1,117.01 -1,117.01 -0.99,117 -0.99,117 -1))';
  bowtie text := 'SRID=4326;POLYGON((117 -1,117.01 -0.99,117.01 -1,117 -0.99,117 -1))';
begin
  -- helpers as local closures are not possible in plpgsql: each check appends to report
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (u1, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'rls-test-1@example.invalid', '{}', now(), now()),
         (u2, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'rls-test-2@example.invalid', '{}', now(), now());
  select workspace_id into ws1 from public.workspace_members where user_id = u1 and role = 'owner';
  select workspace_id into ws2 from public.workspace_members where user_id = u2 and role = 'owner';
  if ws1 is not null and ws2 is not null and ws1 <> ws2 then pass := pass + 1; report := report || E'\nPASS personal workspace per new member';
  else fail := fail + 1; report := report || E'\nFAIL personal workspace per new member'; end if;

  -- ------------------------------------------------ member 1
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u1::text, true);

  insert into public.areas (workspace_id, name, boundary) values (ws1, 'Test A', sq::extensions.geometry) returning id into a1;
  select area_m2 into m from public.areas where id = a1;
  -- 0.01° × 0.01° between 1° S and 0.99° S, closed-form WGS 84 ellipsoid area: 1,230,727 m²; allow 0.1 %
  if abs(m - 1230727) < 1231 then pass := pass + 1; report := report || format(E'\nPASS area on the ellipsoid (%s m²)', round(m::numeric));
  else fail := fail + 1; report := report || format(E'\nFAIL area on the ellipsoid (%s m²)', m); end if;

  begin
    insert into public.areas (workspace_id, name, boundary) values (ws1, 'Bowtie', bowtie::extensions.geometry);
    fail := fail + 1; report := report || E'\nFAIL self-intersecting boundary accepted';
  exception when sqlstate '22023' then
    get stacked diagnostics t = message_text;
    pass := pass + 1; report := report || E'\nPASS self-intersection rejected: ' || t;
  end;
  begin
    insert into public.areas (workspace_id, name, boundary) values (ws1, 'Empty', 'SRID=4326;POLYGON EMPTY'::extensions.geometry);
    fail := fail + 1; report := report || E'\nFAIL empty boundary accepted';
  exception when sqlstate '22023' then pass := pass + 1; report := report || E'\nPASS empty boundary rejected';
  end;
  begin
    insert into public.areas (workspace_id, name, boundary) values (ws1, 'Line', 'SRID=4326;LINESTRING(117 -1,117.1 -1)'::extensions.geometry);
    fail := fail + 1; report := report || E'\nFAIL line accepted as boundary';
  exception when sqlstate '22023' then pass := pass + 1; report := report || E'\nPASS line rejected as boundary';
  end;
  begin
    insert into public.areas (workspace_id, name, boundary) values (ws2, 'Into other workspace', sq::extensions.geometry);
    fail := fail + 1; report := report || E'\nFAIL area created in another member''s workspace';
  exception when insufficient_privilege then pass := pass + 1; report := report || E'\nPASS cannot create an area in another workspace';
  end;

  -- boundary edit: version + history; workspace cannot be changed
  update public.areas set boundary = 'SRID=4326;POLYGON((117 -1,117.02 -1,117.02 -0.99,117 -0.99,117 -1))'::extensions.geometry,
                          workspace_id = ws2 where id = a1;
  select count(*) into n from public.areas where id = a1 and version = 2 and workspace_id = ws1;
  if n = 1 then pass := pass + 1; report := report || E'\nPASS edit bumps version, workspace unchanged';
  else fail := fail + 1; report := report || E'\nFAIL edit version/workspace'; end if;
  select count(*) into n from public.area_boundary_versions where area_id = a1 and version = 1;
  if n = 1 then pass := pass + 1; report := report || E'\nPASS old boundary kept';
  else fail := fail + 1; report := report || E'\nFAIL old boundary not kept'; end if;

  insert into public.areas (workspace_id, name, boundary)
    values (ws1, 'Test B', 'SRID=4326;POLYGON((117.015 -1,117.03 -1,117.03 -0.99,117.015 -0.99,117.015 -1))'::extensions.geometry) returning id into a2;
  select count(*) into n from public.area_overlaps(ws1, (select boundary from public.areas where id = a2), a2) o where o.area_id = a1 and o.overlap_m2 > 0;
  if n = 1 then pass := pass + 1; report := report || E'\nPASS overlap warning finds the other area';
  else fail := fail + 1; report := report || E'\nFAIL overlap warning'; end if;

  insert into public.projects (area_id, workspace_id, name) values (a1, ws2, 'Spoofed workspace') returning id into p1;
  select count(*) into n from public.projects where id = p1 and workspace_id = ws1;
  if n = 1 then pass := pass + 1; report := report || E'\nPASS project takes workspace from its area';
  else fail := fail + 1; report := report || E'\nFAIL project workspace'; end if;
  insert into public.field_records (id, area_id, kind, geom, captured_at)
    values (gen_random_uuid(), a1, 'marker', 'SRID=4326;POINT(117.005 -0.995)'::extensions.geometry, now());

  update public.areas set archived_at = now() where id = a2;
  select count(*) into n from public.activity_log where workspace_id = ws1 and entity = 'areas' and action = 'archive';
  if n = 1 then pass := pass + 1; report := report || E'\nPASS archive recorded in activity';
  else fail := fail + 1; report := report || E'\nFAIL archive activity'; end if;
  begin
    insert into public.activity_log (workspace_id, action, entity) values (ws1, 'forged', 'areas');
    fail := fail + 1; report := report || E'\nFAIL client wrote activity history';
  exception when insufficient_privilege then pass := pass + 1; report := report || E'\nPASS activity history is server-written only';
  end;

  begin
    insert into storage.objects (bucket_id, name, owner_id) values ('projects', ws1 || '/' || a1 || '/test.wmp', u1::text);
    pass := pass + 1; report := report || E'\nPASS member stores a file in own workspace folder';
  exception when others then
    get stacked diagnostics t = message_text;
    fail := fail + 1; report := report || E'\nFAIL own storage upload: ' || t;
  end;

  -- ------------------------------------------------ member 2
  perform set_config('request.jwt.claims', json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u2::text, true);

  select (select count(*) from public.areas where workspace_id = ws1)
       + (select count(*) from public.projects where workspace_id = ws1)
       + (select count(*) from public.field_records where workspace_id = ws1)
       + (select count(*) from public.area_boundary_versions where workspace_id = ws1)
       + (select count(*) from public.activity_log where workspace_id = ws1)
       + (select count(*) from public.workspaces where id = ws1)
       + (select count(*) from storage.objects where bucket_id = 'projects' and name like ws1 || '/%') into n;
  if n = 0 then pass := pass + 1; report := report || E'\nPASS other member sees nothing of workspace 1';
  else fail := fail + 1; report := report || format(E'\nFAIL other member sees %s rows of workspace 1', n); end if;

  update public.areas set name = 'hijacked' where id = a1;
  delete from public.areas where id = a1;
  delete from public.projects where id = p1;
  begin
    insert into public.projects (area_id, workspace_id, name) values (a1, ws2, 'Into foreign area');
    fail := fail + 1; report := report || E'\nFAIL project added to another member''s area';
  exception when not_null_violation or insufficient_privilege then
    pass := pass + 1; report := report || E'\nPASS cannot add a project to another member''s area';
  end;
  begin
    insert into storage.objects (bucket_id, name, owner_id) values ('projects', ws1 || '/' || a1 || '/evil.wmp', u2::text);
    fail := fail + 1; report := report || E'\nFAIL file written into another workspace folder';
  exception when insufficient_privilege then pass := pass + 1; report := report || E'\nPASS cannot write into another workspace folder';
  end;

  -- ------------------------------------------------ signed out
  perform set_config('role', 'anon', true);
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  perform set_config('request.jwt.claim.sub', '', true);
  begin
    select count(*) into n from public.areas;
    fail := fail + 1; report := report || E'\nFAIL signed-out client can query areas';
  exception when insufficient_privilege then pass := pass + 1; report := report || E'\nPASS signed-out client has no access';
  end;

  -- ------------------------------------------------ back as owner: member 2 changed nothing; account deletion
  perform set_config('role', 'postgres', true);
  select count(*) into n from public.areas where id = a1 and name = 'Test A';
  select n + count(*) into n from public.projects where id = p1;
  if n = 2 then pass := pass + 1; report := report || E'\nPASS other member could not edit or delete';
  else fail := fail + 1; report := report || E'\nFAIL other member changed data'; end if;

  delete from auth.users where id = u1;
  select count(*) into n from public.workspaces where id = ws1;
  select n + count(*) into n from public.areas where workspace_id = ws1;
  if n = 0 then pass := pass + 1; report := report || E'\nPASS account deletion removes the personal workspace and its areas';
  else fail := fail + 1; report := report || E'\nFAIL account deletion left data'; end if;

  raise exception 'RLS TEST (rolled back) PASS % / FAIL % %', pass, fail, report;
end
$test$;
