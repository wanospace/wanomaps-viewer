# WanoMaps — shared data model proposal (Phase 05)

Additive only. `profiles` and its policies stay as they are. No production data exists besides the owner's profile. Every change ships as a migration file in `supabase/migrations/`, and is applied only after approval.

## 1. Principles

- **Workspace now, multi-client later.**
  - Every row hangs off a `workspace`. In Phase 05 each user gets one personal workspace, created at sign-up.
  - `workspace_members` already exists with roles, so Phase 07 can add organisations and clients without reshaping tables.
  - No branding, per-client projects or separate backends.
- **Geometry in PostGIS**, SRID 4326. Area and length are computed on the geography type, which gives the same ellipsoidal result as the app's geodesy.
- **Large GIS data stays in files, not rows.**
  - WMP packages and big layers live in Storage (WMP as-is, optionally PMTiles).
  - Rows hold metadata and small geometries: boundaries and field records.
- **Never modify user geometry silently.**
  - Invalid geometry is rejected with `ST_IsValidReason`.
  - Repair is a separate, explicit user action that saves a new version.
- **Append-only activity log**, written by triggers, so clients cannot forge or skip it.

## 2. Tables

| Table | Key columns | Notes |
|---|---|---|
| `workspaces` | id, name, created_by, created_at | one personal workspace per user (trigger at sign-up, beside `handle_new_member`) |
| `workspace_members` | workspace_id, user_id, role (`owner`/`editor`/`viewer`) | Phase 05: only the owner. Ready for sharing later. |
| `area_categories` | id, workspace_id (null = built-in), name | built-in: Plantation, Forestry, Mining, Agriculture, Conservation, Infrastructure, Custom. A workspace can add its own. |
| `areas` | id, workspace_id, name, description, category_id, boundary `geometry(MultiPolygon,4326)`, boundary_source (drawn/geojson/kml/shp/wmp-feature), source_crs, source_attributes jsonb, location jsonb (province, regency… free keys), area_m2 / perimeter_m (generated from geography), vertex_count, created_at, updated_at, archived_at | GIST index on the boundary. A check constraint enforces `ST_IsValid` and non-empty. |
| `area_boundary_versions` | area_id, version, boundary, saved_by, saved_at, note | every boundary edit keeps the old one. Nothing is lost. |
| `projects` | id, area_id, name, description, wmp_uid, wmp_version, manifest jsonb, storage_path, size_bytes, sha256, created_at, updated_at, archived_at | the WMP file is stored unchanged. `wmp_uid` links it to the phone's local copy. |
| `layers` | id, area_id, project_id (nullable), name, kind (wmp-layer/geojson/pmtiles/raster-xyz), storage_path or url, style jsonb (MapLibre), sort_order, visible, opacity, metadata jsonb | per-area layer settings (also fixes Phase 03 item 8 "remember opacity per project") |
| `field_records` | id (client UUID), area_id, project_id, kind (marker/line/polygon/track/photo), geom `geometry(Geometry,4326)`, props jsonb, captured_at, device_id, created_by, updated_at, deleted_at | the client UUID makes upload idempotent. Soft delete. |
| `attachments` | id, workspace_id, owner_table, owner_id, storage_path, mime, size_bytes, sha256, created_by, created_at | photos and documents |
| `analysis_results` | id, area_id, kind (fire-exposure/rainfall/terrain), params jsonb, result jsonb, inputs jsonb (source, window, retrieved_at, data kind), computed_at, computed_by | the area report saved with its provenance. Never shown as current once the inputs are older than their window. |
| `activity_log` | id, workspace_id, area_id, actor, action, entity, entity_id, at, details jsonb | insert by trigger only. Members can read it; nobody can update or delete it. |

## 3. Security (RLS)

- **Membership check:** `is_member(ws uuid, min_role text) returns boolean`.
  - `security definer`, `stable`, `search_path` fixed.
  - Every policy uses it:
    - viewer: select
    - editor: insert / update
    - owner: delete and membership changes
- **Child tables** (areas → projects → layers …) are checked through their workspace. `workspace_id` is denormalised into hot tables, so policies stay one lookup.
- **Storage:**
  - two private buckets: `projects` and `attachments`
  - object path `<workspace_id>/<area_id>/…`
  - storage policies call the same `is_member`
  - downloads use signed URLs with a short life
- **No service-role key in any client.** Edge Functions only where RLS cannot express the rule (none is needed in the first stage).
- **Advisors:** run the Supabase security and performance advisors after each migration; record the results in the testing report.
- **Tests:** SQL tests run in a transaction that is rolled back. Two fake users try to read and write each other's areas, projects, records and storage paths, and every attempt must fail.

## 4. Boundary validation (server is the judge)

| Case | Behaviour |
|---|---|
| Empty geometry | rejected |
| Not a polygon / multipolygon | rejected, with the type named |
| Self-intersection, bad ring | rejected with `ST_IsValidReason` (for example "Self-intersection at 117.1 −0.5"). The client highlights the point. An explicit "Repair (ST_MakeValid) and save as a new version" button is offered; nothing is repaired automatically. |
| Source in another CRS | the client reprojects to 4326 (known EPSG list). `source_crs` is kept. Unknown CRS → rejected with a message. |
| Overlap with other areas in the workspace | allowed, with a warning that names the areas and the overlap in ha |
| Very large boundary | above 200,000 vertices: warning, stored as-is. A simplified display copy is made for lists. Shortcut: the threshold is a guess; tune it after real permits are uploaded. |
| Attributes | kept in `source_attributes` |

## 5. Mobile ↔ server (outline; the brief section on sync was not received)

| Data | Direction | Rule |
|---|---|---|
| Areas | server → phone | read-only on the phone in Phase 05 |
| Projects (WMP) | both | **Upload:** from the phone or the web. **Download:** into the existing import path, so the phone keeps opening WMP exactly as today. |
| Field records | phone → server, server → web | Upsert by client UUID. Per-record `updated_at`: last write wins. A conflict (server row newer than the phone's base) is kept in a conflict list for the user, never dropped. Works offline: a queue is sent when the phone is online. |
| Photos | phone → server | uploaded to `attachments`, original file unchanged |

**WMP compatibility:**
- **No format change.** The area link lives on the server (`projects.area_id`) and on the phone in `project.json` (`area_id`, an additive key).
- Old phones ignore it, and old packages open unchanged.

## 6. Capacity (free tier)

- **Database (500 MB):** boundaries, records and metadata fit easily.
- **Storage (1 GB):** about 20 WMP packages.
  - Options: the Pro plan (100 GB), or keeping WMP files local and uploading only the metadata and field records.
  - **Owner decision before stage 3.**
