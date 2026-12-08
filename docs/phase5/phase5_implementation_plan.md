# WanoMaps — Phase 05 implementation plan (proposal, waiting for approval)

Read with:
- [phase5_initial_audit.md](phase5_initial_audit.md)
- [webgis_architecture_assessment.md](webgis_architecture_assessment.md)
- [data_model_proposal.md](data_model_proposal.md)

## Stages

Each stage ends with tests, docs and a working state.

| # | Stage | Contents | Checks |
|---|---|---|---|
| S1 | Backend foundation | Enable PostGIS. Workspaces, members, categories, areas (+ versions), activity log, `is_member`, RLS, personal workspace at sign-up. Buckets `projects` / `attachments` with policies. | SQL RLS tests with two users; boundary validation cases; advisors clean |
| S2 | WebGIS core | New web client: sign in, Areas list + map, create/edit/archive area (draw, GeoJSON, KML/KMZ, Shapefile zip, pick a polygon from a loaded layer), validation messages, overlap warning, area overview (only computed stats), map workspace (basemaps, layers, order, visibility, opacity, identify, attributes, coordinates, legend, search, PNG export) | unit tests for import/validation; area figures equal to PostGIS and QGIS; browser checks on desktop and tablet widths |
| S3 | Projects | Projects table; upload WMP (web and phone) with SHA-256; manifest read in the browser; layers of a WMP shown on the web map (GeoPackage read with sql.js wasm, simplified for display); archive, duplicate metadata, download | opening the owner's real WMP on the web compared with QGIS; large-layer shortcut documented |
| S4 | Mobile connection | Accounts back on (email); area switcher in the Workspace; download a project of an area into the existing import; field-record upload queue (offline-safe, idempotent); `area_id` in `project.json` | unit tests for the queue and conflicts; emulator test; old WMP files still open; guest offline use unchanged |
| S5 | Analysis on the web | Area report on the web (fire, rainfall, terrain) using the same methods; save results with provenance; history per area | same numbers as mobile on the same inputs |
| S6 | Release | Mobile 0.19.0; web deployed to a preview URL; Phase 05 docs, changelog, Phase 06 recommendations | CI for both; no secrets in either bundle (scan) |

**Order:** S1 → S2 → S3 → S4 → S5 → S6. S4 can start after S1 if the web work is slower than expected.

## Not in Phase 05

- multi-client / white-label / client Supabase projects / DinamikaMaps (Phase 07)
- public shared maps
- WMS server
- PDF print on the web
- web offline mode
- real-time collaboration
- editing WMP layer features on the server

## Owner decisions needed before starting

1. Generic WebGIS in WanoMaps instead of DinamikaMaps (see audit §5.1).
2. Web client in a new repository `wanospace/wanomaps-web`, or a folder in this repository.
3. Hosting: Cloudflare Pages or Vercel (both free for this size).
4. Storage plan for WMP files: the free tier fits about 20 packages.
5. Re-enable accounts. This needs the open dashboard tasks: Redirect URL and custom SMTP.
6. Send the rest of the brief (it was cut off after Part E "Activity history").

## Main risks

| Risk | Mitigation |
|---|---|
| A wrong RLS policy exposes one user's areas to another | Every table gets a two-user SQL test. Advisors are run. `is_member` is the single source. |
| Two clients disagree on numbers | PostGIS computes area, length and validity. The clients only pre-check. |
| Large WMP layers slow the browser | Simplification for display. PMTiles path documented (Builder export) if needed. |
| A breaking change to WMP | None planned; the area link is outside the package. |
| Production Supabase changes | Additive migrations only, reviewed as files first. No data is deleted. |
