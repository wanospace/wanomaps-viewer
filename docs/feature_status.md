# Feature status

Legend: **Not started** · **In progress** · **Implemented** (code exists, compiles) · **Tested** (automated tests pass) · **Verified** (checked on a real device with real data)

Last update: 2026-12-03 (v0.2.0) — Flutter 3.50.1 / Dart 3.14, Android SDK 36. Emulator check on Android 15 (x86_64, **GPU host** — the software renderer SwiftShader draws no map text at all, not even MapLibre's own demo style) with the owner's real package re-exported by Builder 0.7.0.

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
| Map | Basemaps: Street map (OSM), Satellite (Sentinel-2 cloudless, free), Satellite HD (Esri, user's own ArcGIS key), custom XYZ, none | Verified (emulator) | OSM + Sentinel-2 switch instantly (all in one style, hidden ones download nothing); Esri needs a key — not tested |
| Map | Offline raster tilesets (`mbtiles://`) | Verified (emulator) | raster.wmp fixture (DEM tiles z12–14) drawn over satellite; this is the path ECW/GeoTIFF aerial photos take (Builder tiles them on export) |
| Layers | Layer panel: groups, visibility, legend swatches incl. categories | Verified (emulator) | toggling SK_Kawasan off/on works; `lib/map/layer_panel.dart` |
| Attributes | Feature sheet: roles, aliases, field order, hidden fields, linked documents (open with system viewer) | Verified (emulator) | identify on SK_Kawasan shows all attributes; documents not yet tested (package has none linked); `lib/map/feature_sheet.dart` |
| GPS / Tracking | Location, tracks, background | Not started | Tracking tab states this explicitly |
| Annotations / Measurement | Mark, draw, measure | Not started | |
| PDF | In-app PDF reader (pinch zoom, page counter) | Verified (emulator) | plain.pdf; `lib/pdf/pdf_reader_screen.dart` |
| PDF | GeoPDF (ISO 32000 /VP /Measure /GEO) placed on the map; map frame rendered once to ≤4096 px JPEG | Verified (emulator) | geo_layout.pdf (QGIS-style layout) at the right place; `lib/pdf/geopdf.dart`, `test/unit/geopdf_test.dart` |
| Settings | ArcGIS key, custom basemap, DMS coordinates, storage used, attributions | Verified (emulator) | `lib/app/settings_screen.dart` |
| Search / Routing | Geocoding, project search UI, routing | Not started | `GpkgReader.search` exists (no UI yet) |
| Export | GPX / KML / KMZ / GeoJSON | Not started | |
