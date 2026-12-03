# Feature status

Legend: **Not started** · **In progress** · **Implemented** (code exists, compiles) · **Tested** (automated tests pass) · **Verified** (checked on a real device with real data). "Verified (emulator)" = checked by hand on the Android 15 emulator; GPS there comes from `adb emu geo fix`, so field behaviour on a real phone is **still to be checked by the owner**

Last update: 2026-12-04 (v0.11.0 — CHIRPS monthly rainfall, print to georeferenced PDF (A4/A3), compass heading-up, name WanoMaps, membership switched off for testing; v0.10.0 — land cover 10 m, satellite rain, weather forecast; v0.9.0 — optional membership, place name on photos, marker picture symbols; v0.8.0 — marker photos with coordinate stamp + EXIF GPS, generic label preview; v0.7.0 — Bahasa Indonesia, GPS direction arrow, smooth GPS movement; v0.6.0 — Settings menu, readable labels, marker sources, UTM, hotspots near blocks; v0.5.0 — Intelligence Stage 1 + FIRMS fire detections; v0.4.0 — GeoPDF north-up fix, simpler Settings, tracking sheet, feature switches; v0.3.0 Phase 2 — see `docs/phase2_changelog.md`). Earlier: v0.2.0 — Flutter 3.50.1 / Dart 3.14, Android SDK 36. Emulator check on Android 15 (x86_64, **GPU host** — the software renderer SwiftShader draws no map text at all, not even MapLibre's own demo style) with the owner's real package re-exported by Builder 0.7.0.

Fixed in 0.2.0: Anotasi labels (Builder 0.7.0 exports rule-based labels; Viewer draws one label layer per rule with offline glyphs). Remaining gaps: feature sheet title falls back to the layer name when no title field is set in the Builder; KML GroundOverlay images and LGIDict-style GeoPDFs are not placed yet.

| Module | Feature | Status | Evidence / notes |
|---|---|---|---|
| M0 Audit | WMP compatibility audit | Implemented | `docs/wmp_compatibility_audit.md` |
| M0 Audit | Architecture & plan | Implemented | `docs/architecture.md` |
| M0 Audit | Builder-generated fixtures | Tested | `tool/make_fixtures.py` → `test/fixtures/` (vectors, raster, corrupt) + `expected.json` from the Builder's reference reader |
| Toolchain | Flutter / JDK 21 / Android SDK 36 / NDK 28.2 / emulator | Implemented | portable installs in `C:\src`, `tool/setup_toolchain.ps1`; AVD `wano35` (Android 15, x86_64, WHPX) |
| WMP reader | Archive open, `mimetype` header check, zip-slip guard, sizes, SHA-256 on extract | Tested | `lib/wmp/wmp_archive.dart`, unit + integration tests |
| WMP reader | Manifest model + validation (version gate, refs, tree, docs, tilesets) | Tested | `lib/wmp/wmp_manifest.dart` |
| WMP reader | GeoPackage geometry decoder (GPKG header, WKB, Z/M, empty flag) | Tested | `lib/wmp/gpkg_geometry.dart` |
| WMP reader | GeoPackage reader (attributes, by fid/key, search, GeoJSON display copies) | Tested | `lib/wmp/gpkg_reader.dart`; statement-leak bug found by tests and fixed |
| WMP reader | Simplification of very large geometries (display only) | Tested | real package: SK_Kawasan 1 546 621 → 360 977 vertices |
| WMP reader | Style translation WMP → MapLibre (single, categorized, graduated, rule-based, labels, dashes, opacity, zoom limits) | Tested | `lib/wmp/style_translator.dart` |
| WMP reader | Rule-based labels (WMP `label.rules`, bold weight) with bundled offline Open Sans glyphs | Verified (emulator) | Anotasi_Label_Blok_* show A02…A30 coloured by AFD, bold, white halo; glyphs read from APK assets (`asset://`) |
| Projects | Import pipeline with per-component report (background isolate) | Tested | **owner's real `Builder.wmp`: 7/7 layers loaded in 5 s, 0 errors** (local test, data not committed) |
| Projects | Library: list, info, remove, last opened, thumbnail | Verified (emulator) | list + persistence across app restart checked; | `lib/projects/` |
| Projects | Open .wmp from the system file picker | Verified (emulator) | Builder.wmp picked from Downloads, import report 7/7 ✓ |
| Library | One "Open file" for .wmp, .pdf, .kml, .kmz, .gpx, .geojson; sections Projects / Maps & GPS data / Documents | Verified (emulator) | `lib/projects/projects_screen.dart`, `lib/overlays/` |
| Overlays | KML / KMZ / GPX / GeoJSON (WGS 84) on the map: colour per file, names as labels, tap to identify, show/hide, zoom to | Verified (emulator) | patroli.kml (points+line+labels), track.gpx (track+waypoint); parser tests in `test/unit/overlays_and_styles_test.dart` |
| Projects | Open .wmp from other apps (Android intent filter) | Not started | |
| Map | MapLibre workspace, project style, fit to project, zoom, compass, centre coordinates | Verified (emulator) | real Builder.wmp: fits Kalimantan Timur, SK_Kawasan categories (APL/CA/HL/HP/HPK/HPT) in QGIS colours, Aresta blocks at z10, OSM basemap |
| Map | Basemaps: Street map (OSM), Satellite (Sentinel-2 cloudless, free), Terrain, Topographic, own tile server (Advanced), offline MBTiles, none — only usable ones listed | Verified (emulator) | Esri (key-based) removed in 0.4.0 |
| Map | Offline raster tilesets (`mbtiles://`) | Verified (emulator) | raster.wmp fixture (DEM tiles z12–14) drawn over satellite; this is the path ECW/GeoTIFF aerial photos take (Builder tiles them on export) |
| Layers | Layer panel: groups, visibility, legend swatches incl. categories | Verified (emulator) | toggling SK_Kawasan off/on works; `lib/map/layer_panel.dart` |
| Attributes | Feature sheet: roles, aliases, field order, hidden fields, linked documents (open with system viewer) | Verified (emulator) | identify on SK_Kawasan shows all attributes; documents not yet tested (package has none linked); `lib/map/feature_sheet.dart` |
| Map (P2-A) | Basemap selector grouped Online/Offline with attributions; Terrain (hillshade) and Topographic added | Verified (emulator) | Terrain hillshade renders; Topographic/Esri not checked by hand |
| Map (P2-A) | Own compass (reset north), scale bar, DD/DMS centre coordinates (copy), attribution line + credits | Verified (emulator) | |
| Map (P2-A) | Status badges: Loading map, Offline, Offline basemap, GPS, REC | Verified (emulator) | Offline = tile host does not answer an HTTP HEAD twice in a row (30 s check); airplane-mode case not checked by hand |
| Map (P2-A) | Offline raster MBTiles basemap (import from Library, select, remove) | Implemented | code + style test; import not checked by hand (no MBTiles basemap file on the emulator) |
| Markers (P2-B) | Centre crosshair, Add Marker at Center, category/symbol/colour/notes, timestamps | Verified (emulator) | |
| Markers (P2-B) | Details: copy coords, distance/bearing from GPS, edit, move to centre, navigate (`geo:`), export, delete | Verified (emulator) | navigate hands off to an external app — not checked (no maps app on the emulator) |
| Markers (P2-B) | Per-project storage outside the WMP, atomic writes | Tested | `test/unit/userdata_test.dart` |
| Layers (P2-C) | "Created in WanoMaps" section (markers & drawings, tracks) | Implemented | |
| Identify (P2-C) | Yellow highlight with full-precision GeoPackage geometry | Verified (emulator) | SK_Kawasan |
| Measure (P2-D) | Distance / area, geodesic, segment labels, vertex select/move/delete, undo, save | Verified (emulator) + Tested | `test/unit/tools_test.dart`; area 7.56 ha → move vertex → 3.81 ha |
| Draw (P2-D) | Point / line / polygon with style, Edit shape | Tested | shares the measure tool code; line/polygon drawing not separately checked by hand |
| GPS (P2-E) | Real GPS, permission states, accuracy circle, heading, follow, zoom on first fix | Verified (emulator) | real phone: owner to check |
| Tracking (P2-E) | Record/pause/stop, live stats, foreground service, screen off, history, rename, delete — as a sheet over the map (0.4.0, no tab) | Verified (emulator) | points kept arriving with the screen off (13 → 30); long sessions and battery saver on a real phone: owner to check |
| PDF (P2-F) | Reader + GeoPDF | Verified (emulator) | unchanged from 0.2.0 |
| Search (P2-G) | Coordinates, markers, layers, GeoPackage attributes (offline); places via Nominatim (online, on submit only) | Verified (emulator) | "Monas Jakarta" → Monumen Nasional, fly-to + highlight |
| Routing (P2-G) | Valhalla (FOSSGIS) walking/driving, distance, ETA, steps; labelled Online only | Verified (emulator) | GPS → Monas: 2.92 km, 38 min walking, line drawn. Public demo server, fair use; no offline routing |
| Export (P2-H) | GPX / KML / KMZ / GeoJSON via Save dialog (per item or all) | Verified (emulator) | GPX track (33 trkpt) saved to Downloads; KML/KMZ/GeoJSON covered by unit tests only |
| Design system | Light/dark tokens, neutral surfaces, thin borders, semantic data colours | Verified (emulator) | `lib/app/theme.dart` |
| Intelligence | Dataset model, connector interface, cache, time window, area, catalogue (search, filters, favourites, details) | Verified (emulator) + Tested | `lib/intel/`, `test/unit/intel_test.dart` |
| Intelligence — Fire | NASA FIRMS active fire detections (VIIRS ×3, MODIS), age colours, density, inspection, offline copy | Verified (emulator) against the NASA file | real phone: owner to check |
| Projects | Open .wmp from other apps (Android intent filter) | Not started | still open |
| Settings (0.6.0) | Menu with sub-pages (Appearance, Map tools, Battery & data, Privacy & security, Language, Storage, Advanced, About) | Verified (emulator) | `lib/app/settings_screen.dart` |
| Map (0.6.0) | WMP labels at least 10 px, Label size setting | Verified (emulator) | Builder 0.7.0 package: block labels readable at z15+; older packages carry no labels → import report says so |
| Markers (0.6.0) | Mark at crosshair / GPS position (accuracy) / typed coordinates (DD, DMS, UTM) | Verified (emulator) | UTM `50N 542624 82179` → 0.743482, 117.383080 lands in block B33; GPS flow on a real phone **still to be checked** |
| Coordinates (0.6.0) | UTM parse/format, UTM centre display and marker row | Tested | `test/unit/utm_test.dart` (real X_UTM/Y_UTM samples < 0.5 m) |
| Intelligence (0.6.0) | Hotspots near my blocks — **moved to DinamikaMaps in 0.7.0** (`parked/dinamikamaps/`) | Parked | real data: 2 detections within 2 km of A33 · Afd II (closest 120 m); `test/unit/proximity_test.dart` |
| Language (0.7.0) | English / Bahasa Indonesia for app text | Tested | `test/unit/i18n_test.dart` checks every `tr()` text has an entry |
| GPS (0.7.0) | Direction arrow (compass, GPS course when moving) | Tested | `test/unit/gps_smooth_test.dart` (azimuth math); real-phone compass **still to be checked by the owner** |
| GPS (0.7.0) | Smooth dot/camera movement between fixes | Tested | `test/unit/gps_smooth_test.dart`; feel on a real phone **still to be checked** |
| Markers (0.8.0) | Photo at my position: camera, coordinate stamp, EXIF GPS, gallery copy | Verified (emulator) | stamp "GPS ±5 m"; EXIF read back with Pillow (0°44'36.594"N 117°22'59.154"E, WGS-84, ±5 m); `test/unit/geophoto_test.dart`; real phone camera **still to be checked** |
| Markers (0.8.0) | Photo strip, viewer, share, delete in marker details | Verified (emulator) | delete removes the file and the thumbnail |
| Account (0.9.0) | Sign in / sign up page (Google, email), members-only prompt | Built, partly verified (emulator) | page and prompts checked; real sign-up, Google and email links **not tested**: Google provider, redirect URL and SMTP need the owner's dashboard steps (`docs/accounts_plan.md`) |
| Account (0.9.0) | Supabase profiles table, RLS, delete-account function | Verified (server) | signed-out REST calls refused (42501) for the table and the function; security advisor clean apart from the intended function |
| Account (0.9.0) | Guest limit 2 PDF+WMP, locked files kept; fires + topo for members | Verified (emulator) | 4 files → 2 oldest open, 2 locked with prompt; fire layer switched off for guests; `test/unit/member_limits_test.dart` |
| Markers (0.9.0) | 46 picture symbols in 4 groups | Verified (emulator) | tree pin drawn on the map, tip on the point |
| Markers (0.9.0) | Place name instead of "GPS ±m" on photos | Verified (emulator) | photo at a public Samarinda point stamped "Pelabuhan, Samarinda Kota, Samarinda, Kalimantan Timur"; EXIF still holds ±5 m; `test/unit/place_name_test.dart` |
| Intelligence (0.10.0) | Land cover 10 m (Impact Observatory/Esri, 2017–2025), year picker, legend | Verified (emulator) | drawn over East Kalimantan; 2025 vs 2018 differ visibly; legend colours taken from the service legend; `test/unit/rain_landcover_weather_test.dart` |
| Intelligence (0.10.0) | Rain now (NASA IMERG 30-min via GIBS) with time pill | Verified (emulator) | newest half-hour asked from GIBS; pill "Hujan · 17:30–18:00 WITA (6 jam lalu)"; tiles drawn above land cover |
| Intelligence (0.10.0) | Weather forecast sheet (Open-Meteo) for the map centre | Verified (emulator) | now, 24 h and 3 days shown in Indonesian; position rounded to 0.01° (unit test); labelled forecast |
| Intelligence (0.10.0) | Sentinel-2 entry moved to "Satellite Imagery" | Verified (emulator) | |
| Intelligence (0.11.0) | CHIRPS v3 monthly rainfall (total mm / % of CHPclim normal), month picker, tap value | Tested (unit + live) | `test/unit/chirps_test.dart` (LZW, TIFF, colours, no data stays transparent); live read Pontianak matches a Python read (`test/integration/chirps_live_test.dart`, WANOMAPS_LIVE=1). Not yet seen on the emulator: the CHC server answered HTTP 429 (rate limit) on 2026-12-04 |
| Map (0.11.0) | Compass: north-up, second tap follows the phone's heading | Verified (emulator) | button lights up; map turned after the emulator's magnetic field was rotated |
| Print (0.11.0) | Print map to georeferenced PDF (A4/A3, landscape/portrait), generic layout, date of issue | Verified (emulator + GDAL) | A4 landscape and A3 portrait saved on the emulator; GDAL reads EPSG:3857 and the centre equals the on-screen coordinate; printed north-up while the map was rotated; map state restored afterwards; `test/unit/print_test.dart` |
| Accounts (0.11.0) | Membership / sign-in switched off for testing | Verified (emulator) | no sign-in menu, no Member tag |
