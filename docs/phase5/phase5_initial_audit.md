# WanoMaps — Phase 05 initial audit

Date: 8 December 2026. Read-only: no code, schema or data was changed.

## 1. Previous phases

| Phase | Status | Evidence |
|---|---|---|
| 01 Technical audit | done | `docs/audit/phase01_audit.md` |
| 02 Design system, accounts, field tools | done | `docs/phase2/` |
| 03 GIS enhancements | done, 0.17.0 | `docs/phase3/` |
| 04 Map intelligence and UI/UX | **done, 0.18.0+24**, CI green on `365d3f3` | `docs/phase4/` (all 17 documents) |

Phase 04 items that are **not** available and must not be assumed in Phase 05:
- flood susceptibility (a separate session is working on flood and hydrogeology layers)
- NDVI
- BMKG / daily rainfall
- area report for imported KML/GeoJSON polygons
- physical-phone tests

## 2. Mobile app as built

- **Stack:** Flutter 3.50.1, maplibre_gl 0.28.1, Riverpod 3, sqlite3 (FFI), supabase_flutter 2.18. 82 Dart files.
- **Platform:** Android only. There is no `web/` folder; the app has never been built for the web.
- **Projects:**
  - A WMP package is unpacked into `documents/wanomaps/projects/<uid>/` together with a `project.json` summary.
  - Packaged data is read-only (decision V6).
  - There is no project database: the library is a scan of folders (`lib/projects/project_library.dart`).
- **User data:**
  - markers, drawn shapes, tracks and photos: JSON files per project (`AnnotationStore`)
  - photos: separate files
  - Unknown keys from newer versions are preserved.
- **Overlays:**
  - KML/KMZ/GPX/GeoJSON are converted once to GeoJSON.
  - GeoPDF is converted to an image.
  - Both are stored under `overlays/<id>/`.
- **Analysis:**
  - pure Dart, deterministic
  - `geo/geodesy.dart`, `geo/spatial.dart`, `intel/analysis.dart`
  - checked against QGIS
- **Accounts:**
  - Code exists (email, Google, profile, account deletion).
  - It is **switched off**: `kAccountsEnabled = false` since 0.11.0.
  - Google sign-in, Redirect URL and SMTP are still open owner tasks.
- **Web-portability blockers:**
  - 27 of the 82 files import `dart:io`.
  - Three core readers use `sqlite3` through FFI: GeoPackage, MBTiles and import.
  - Storage is file-based.

## 3. WMP format

- A ZIP containing `manifest.json`, a GeoPackage, styles, documents and MBTiles tilesets.
- Versions are negotiated (`lib/wmp/wmp_version.dart`): the same major version is required, and a newer minor version is accepted.
- Producer: the QGIS plugin WanoMaps Builder (`07_Developing/wanomaps-builder`).
- **The format has no notion of an area or a workspace.** A project is identified by `manifest.uid`.

## 4. Supabase (project `zbvnywrvxkrvkwdqfubt`, read-only queries)

| Item | Found |
|---|---|
| Tables in `public` | `profiles` only (id, display_name, created_at, updated_at) |
| RLS | on; members read and update only their own row |
| Functions | `delete_my_account`, `handle_new_member` (sign-up trigger), `touch_updated_at`, `rls_auto_enable` |
| Extensions | plpgsql, pgcrypto, uuid-ossp, pg_stat_statements, vault. **PostGIS is not enabled.** |
| Storage buckets | **none** |
| Edge Functions | none |
| Users | 1 (the owner) |
| Migrations in the repo | `supabase/migrations/20261203130000_member_profiles.sql` |

So there is no shared data infrastructure yet. Phase 05 starts from an almost empty backend. That means there is no existing data to migrate, but every table, policy and bucket is new.

## 5. Conflicts and dependencies

1. **Earlier owner decision (3 December 2026):** "WebGIS" and plantation-specific features were planned for DinamikaMaps, not WanoMaps.
   - This brief puts a **generic** WebGIS and multi-area management into WanoMaps. Plantation is only one area category, with nothing hardcoded.
   - The proposal follows the brief and keeps plantation-only logic out (no blocks, afdeling or estate reports). **Please confirm.**
2. **Accounts must come back on** for anything shared. That depends on the open owner tasks: Redirect URL and custom SMTP. Google sign-in is optional; email login is enough to start.
3. **Supabase free-tier limits:** 500 MB database and 1 GB storage.
   - A WMP package is 30–60 MB, so about 20 packages would fill storage.
   - This decides how project files are stored (see the data model).
4. **The brief was cut off** in Part E ("Activity history"). Parts after that (probably sync, security, testing and deliverables) were not received. This proposal covers A–E and gives a sync and security outline. It will be adjusted once the rest arrives.

## 6. What must not change

- Opening, importing and drawing existing WMP files on the phone.
- Offline use without an account.
- The guest file limit logic (it is unused while accounts are off).
- Deterministic analysis.
- The no-secrets-in-client rule.
