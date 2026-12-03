# Phase 2 audit — WanoMaps Viewer 0.2.0 (2026-12-03)

Audit of the existing repository before Phase 2 work. Nothing listed here as "working" is being
rewritten; Phase 2 adds modules next to it.

## 1. What exists

| # | Area | Current implementation |
|---|---|---|
| 1 | Architecture | Flutter 3.50 / Dart 3.14, Riverpod 3 (`NotifierProvider`, legacy `StateProvider`), feature folders under `lib/` (`app`, `map`, `projects`, `overlays`, `pdf`, `wmp`). `lib/wmp` is pure Dart (no Flutter), unit-tested. |
| 2 | Map rendering | **MapLibre Native** through `maplibre_gl` 0.28.1. One JSON style is built per content set (`lib/map/style_builder.dart`): basemaps → GeoPDF images → project layers (GeoJSON display copies or `mbtiles://` rasters) → imported overlays. Layer visibility and basemap switching are done on the live map (no rebuild). |
| 3 | Map dependencies | `maplibre_gl`, bundled Open Sans glyphs (`asset://`), `pdfx` (PDF raster), `xml`, `archive`, `sqlite3` (GeoPackage). |
| 4 | WMP import | `lib/projects/import_service.dart`: background isolate; validates archive, extracts, writes simplified GeoJSON display copies, per-component report; projects stored in `documents/wanomaps/projects/<uid>/`. |
| 5 | Project model | `ProjectSummary` (project.json) + `WmpManifest` (manifest.json) + `styles.json`. |
| 6 | Layer model | `WmpLayer` (kind, geometry type, schema, style/label ids, tileset, zoom limits), `WmpTreeNode` groups, `WmpLegendEntry`. |
| 7 | Navigation | `NavigationBar` with 4 tabs in an `IndexedStack`: Maps, Library, Tracking (placeholder), Settings. |
| 8 | Android permissions | `INTERNET` only. |
| 9 | Local storage | App documents dir: projects, overlays (`overlays/<id>/overlay.json` + data), settings (`settings.json` in app support). No user-data store yet. |
| 10 | Map workspace UI | Title/coordinate pill (updates on camera idle), FAB column: Layers, Basemap, Zoom to data, +, −. MapLibre's native compass (only visible while rotated). |
| 11 | Placeholders | Tracking tab (`NotImplementedScreen`). No GPS, markers, measuring, drawing, search, routing, export. |

### Working and verified (keep as is)
WMP import + report, project library, style translation incl. rule-based labels, layer panel with
legend, identify sheet with documents, overlays (KML/KMZ/GPX/GeoJSON), GeoPDF placement, PDF
reader, basemaps OSM / Sentinel-2 / Esri (key) / custom / none, offline `mbtiles://` rasters,
settings.

## 2. Map engine capabilities vs. Phase 2 needs

MapLibre already provides pan, pinch zoom, rotate and tilt gestures, GeoJSON sources that can be
replaced at runtime (`setGeoJsonSource`), images for symbols, `queryRenderedFeatures`,
`toScreenLocation`/`toLatLng`, camera updates incl. `bearingTo`, and live camera positions
(`trackCameraPosition` + controller listener). **No second map engine is needed.**

Missing on our side:
* live coordinate / bearing / scale feedback while the camera moves (today only on idle);
* own compass (reset north) and scale bar widgets;
* terrain, topographic and offline-file basemaps; online/offline status;
* runtime "user" sources for markers, measurement, drawing, selection highlight, GPS position, tracks;
* GPS (no location plugin, no permissions), foreground-service tracking;
* user-data storage separate from WMP packages; export writers;
* search and routing modules.

## 3. Limitations found

* `maplibre_gl` exposes no per-tile load/error events to Dart. Tile loading indicators and
  per-tile error reporting cannot be exact; we show a connectivity status for online basemaps and
  rely on MapLibre's overzooming / blank tiles for missing tiles.
* Feature dragging is only available for the plugin's annotation API, not for style GeoJSON
  layers. Vertex editing therefore uses select-then-move-to-crosshair (precise, works with gloves)
  plus tap-to-add.
* Layer re-ordering at runtime is not exposed by the plugin (no `moveLayer`); Builder order is kept.
* The Android emulator's default software GPU (SwiftShader) renders no map text; verification uses
  `-gpu host`. GPS on the emulator only receives positions injected by the emulator itself — real
  GPS and background behaviour must be checked on a phone.

## 4. Decisions

| Topic | Decision | Reason |
|---|---|---|
| Map engine | Keep MapLibre | Already verified with real data; covers every Phase 2 rendering need |
| Terrain basemap | Hillshade computed on the device from **Terrain Tiles on AWS** (Mapzen terrarium DEM, AWS Open Data, attribution) via a MapLibre `raster-dem` source | Free, licence allows it, no key, no scraping |
| Topographic basemap | **OpenTopoMap** (CC-BY-SA, light use with attribution) | Authorised topo raster without a key |
| Offline basemap | User-supplied raster `.mbtiles` opened from Library | Data the user is entitled to; works with no network |
| GPS | `geolocator` (fused provider, permission handling, Android foreground-service notification) | Maintained, supports locked-screen tracking without background-location permission |
| User data | JSON documents per project in `documents/wanomaps/userdata/<project uid or "global">/`, atomic writes; tracks as one file each | Never touches WMP packages; easy to back up/export |
| Geodesy | Vincenty inverse on WGS 84 for distances; area by spherical excess on the authalic sphere | Ellipsoidal distances; area error well below 0.5 % — documented |
| Search | Local first (coordinates, project features, markers); online Nominatim only on explicit submit, with attribution and the usage policy (1 req/s, identifying User-Agent) | Separates offline search from online geocoding |
| Routing | Valhalla on the FOSSGIS public server (OSM data), online only and labelled so | Real routes with turn-by-turn; offline routing needs road graphs on the phone (later) |

## 5. Implementation sequence

A map foundation → B crosshair & markers → C layer workspace/highlight → D measurement & drawing →
E GPS & tracking (+GPX) → F PDF (mostly done: reader + GeoPDF) → G search & routing → H offline &
export. Each step: analyze, tests, APK, emulator check, `docs/feature_status.md`,
`docs/phase2_changelog.md`.
