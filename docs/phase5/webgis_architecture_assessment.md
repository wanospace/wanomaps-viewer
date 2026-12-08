# WanoMaps — WebGIS architecture assessment (Phase 05 proposal)

## 1. Options

| | A. Flutter Web (same app) | B. Web client, MapLibre GL JS | C. Web client, OpenLayers |
|---|---|---|---|
| Code reuse | Highest in theory. In practice, 27/82 files use `dart:io` and the GeoPackage/MBTiles readers use sqlite3 FFI; both need rewrites or wasm ports. | Style JSON reused as-is: the mobile app already builds MapLibre style JSON, so a WMP style translates the same way. Domain rules are re-implemented in TypeScript. | Styles must be translated again (OL style functions). Little reuse. |
| Vector rendering | maplibre_gl's web backend wraps MapLibre GL JS, but the plugin API has gaps: per-feature state, some layer options, events | WebGL, vector tiles, data-driven styles. Fastest for large vector data. | Canvas/WebGL. Good, but slower on 100k+ features without vector tiles. |
| Raster | XYZ / MBTiles via plugin | XYZ, PMTiles, COG via plugins, hillshade, terrain | **Strongest**: WMS/WMTS, GeoTIFF/COG native, client-side reprojection |
| CRS | Web Mercator only | Web Mercator only. Data must be reprojected to 4326 first (the Builder already does this). | Any CRS via proj4 |
| Large datasets | Same as B, plus the Flutter canvas overhead | PMTiles / vector tiles from static storage, no tile server | Same, with more work |
| Offline (web) | Weak | Service worker + PMTiles: possible, limited | Same as B |
| Complexity | Looks low, is high: platform splits throughout the code | Medium: new codebase, small dependency set | Medium–high |
| UX on desktop | Flutter web: large bundle (~2–4 MB), non-native text selection, scrolling and accessibility | Native web | Native web |
| Maintenance | One codebase, but with conditional imports everywhere | Two clients sharing one backend and one style format | Two clients, two style systems |

## 2. Recommendation

**Option B: a shared Supabase backend, with the Flutter mobile app kept and a separate web client in TypeScript using MapLibre GL JS.**

**Why:**
- The mobile app is built around files, FFI SQLite and offline packages. Porting it to the web would cost more than writing a focused web workspace, and it risks breaking the mobile app.
- MapLibre GL JS uses the same style specification as the mobile renderer. Layer styles, basemaps and colours stay identical on both clients.
- PMTiles allow large layers to be served as static files from Storage, with no tile server to run.

**Trade-offs accepted:**
- **Domain rules exist twice** (Dart and TypeScript): areas, measurements, validation.
  - Mitigation: geometry validation, area and length are computed **in PostGIS**, so both clients show the same numbers.
  - Clients only pre-check.
- **OpenLayers is better for exotic CRS and WMS.** WanoMaps data reach the web already in WGS 84, and WMS is not a current requirement. If WMS/WMTS becomes needed, MapLibre supports raster WMS through tile URLs.

**Proposed web stack (small):**

| Purpose | Choice |
|---|---|
| build and language | Vite + TypeScript |
| UI | Preact or plain TS components. No heavy UI kit; Phase 04 tokens become CSS variables. |
| map | maplibre-gl |
| auth and data | @supabase/supabase-js |
| geometry checks and drawing | @turf/* (only the modules used) and a draw tool (terra-draw) |
| large layers | pmtiles |
| import | JSZip (KMZ, WMP), shpjs (Shapefile zip), @tmcw/togeojson (KML/GPX) |

**Hosting:** a static site (Cloudflare Pages or Vercel), with no server code. All privileged work goes through RLS, or through Edge Functions where needed.

**Repository:** a new repository `wanospace/wanomaps-web`, owned by the `wanospace` account. It keeps the Flutter CI untouched. Supabase migrations stay in `wanomaps-viewer/supabase/migrations/` as the single source of truth. **Owner decision needed:** new repository vs a folder in this one.

## 3. WebGIS navigation (proposed)

```
Areas (home)                      list + map of all area boundaries, archive filter
└─ Area                           ← area switcher in the top bar, always visible
   ├─ Overview                    boundary map, computed stats only, recent activity
   ├─ Map workspace               map first: layers, basemaps, identify, measure, legend, export PNG
   ├─ Projects                    WMP projects in this area: upload, open on map, archive, download
   ├─ Field records               markers / tracks / photos synced from phones
   └─ Analysis                    area report (fire, rainfall, terrain) + saved results
Settings                          account, workspace members (later), categories
```

**Not in Phase 05**, because the product does not justify them yet:
- a separate "Overview" across all areas (the Areas page shows totals)
- "Shared Maps" (needs public links and their security)
- a separate "Layers and Datasets" section (layers live inside projects and areas)
- "Map Intelligence" as a section: it is a panel inside the map workspace, as on mobile

## 4. Map workspace (web)

Map first, with panels on the left (layers) and right (identify/attributes) that can be collapsed.

**Included:**
- pan / zoom, basemap switcher (the same licensed sources as mobile)
- layer order, visibility and opacity (saved per area)
- identify and attribute table for the selected feature
- coordinate display (WGS 84 / UTM), scale, search (features in loaded layers + geocoder)
- area boundary always drawn, legend
- area report entry
- export of the current view as PNG with a scale bar and attribution

**Shortcut:** PDF print stays on mobile in Phase 05.

**Map intelligence on the web:**
- FIRMS and CHIRPS through the same public endpoints. These endpoints need no secret key; if any key is needed later, it goes through an Edge Function.
- Observation / forecast / model labels and timestamps, as on mobile.
