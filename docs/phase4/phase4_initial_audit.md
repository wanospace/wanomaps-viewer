# WanoMaps — Phase 04 initial audit

Date: 5 December 2026. Version audited: 0.17.0+23 (commit `cb3bd7c`). The audit covered the repository, the Phase 01–03 documents, and the release build running on the Android emulator (screenshots "before" kept outside the repository).

The owner approved the whole of Phase 04 in advance ("lanjut phase 4 dan tanpa minta persetujuan"). So the plan in `phase4_implementation_plan.md` is carried out without the approval stop that the brief asks for. Every decision is recorded in these documents.

## 1. What the app is today

- **Structure:** one Flutter app, about 20,000 lines of Dart in `lib/`, split by feature: `map/`, `intel/`, `projects/`, `userdata/`, `print/`, `gps/`, `geo/`, `wmp/`, `overlays/`, `account/`, `app/`.
- **State:** Riverpod.
- **Map:** MapLibre GL 0.28.
- **Tests:** 157 pass. `flutter analyze` reports 31 infos and no warnings.
- **Navigation:** three bottom tabs: Maps (opens first), Library, Settings.
- **Design system:** a "Precision & Technical" theme from Phase 02 (`lib/app/theme.dart`).
  - Charcoal and white surfaces, one teal accent, thin borders.
  - `DataColors` for data kinds: observation, forecast, model, historical.
  - Radius tokens (`Tok`).
  - **Missing:** a spacing scale, a type scale, and shared components. Every screen builds its own headers, pills, empty states and rows.

## 2. Verified against the documentation

| Area | Documentation says | Checked in code / app | Result |
|---|---|---|---|
| Map Intelligence catalogue | 11 connectors, 9 shown, 2 paused | `intel/catalog.dart`, `gov_maps.dart` (`kPausedGovLayers`) | matches |
| Fire (FIRMS) | VIIRS ×3 + MODIS, SE Asia CSV, 24 h / 48 h / 7 days | `connectors/firms.dart` | matches; no trend or area statistics yet |
| Rain now (IMERG) | GIBS tiles, newest half hour | `connectors/rain.dart` | matches |
| Monthly rain (CHIRPS v3) | GeoTIFF read on the phone, % of normal from CHPclim | `connectors/chirps.dart`, `tiff_lite.dart` | matches; the grid is kept in memory (`RasterGrid`), so statistics over an area are possible |
| Weather (Open-Meteo) | forecast for one place | `connectors/weather.dart`, `weather_sheet.dart` | matches; labelled Forecast |
| Land cover (Esri / IO 10 m) | yearly tiles, probed | `connectors/landcover.dart` | matches; tiles only, no class values for area statistics |
| Terrain | hillshade and contour basemaps, DEM sampler for profiles | `catalog.dart`, `geo/elevation.dart` | matches; `DemSampler.heightAt` can sample heights inside an area |
| Flood | none | — | **no flood dataset exists** |
| Area analysis | P1–P4 measures, overlap, markers inside | `geo/spatial.dart` | no environmental statistics per area |

## 3. Defects found during the audit

1. **Empty filter chips in the intelligence catalogue.** In the release build only "All" shows its label. "On map" and "Favourites" render as empty outlined boxes. Fixed in Phase 04 with the new chip style.
2. **Ten floating buttons in one column** on the map (clean map, intelligence, layers, basemap, print, compass, location, zoom to data, zoom in, zoom out). On a 6-inch phone they cover the right fifth of the map from the search bar down to the toolbar. This is a usability problem, not only a visual one.
3. **The status pill row** wraps under the search bar, and each pill has its own shadow. With three layers on, the row reaches the middle of the map.

## 4. Scope decisions for Phase 04

- **Kept:** every feature, the WMP reader, MapLibre, the style translator, the offline caches, the data kinds and the "missing data is never zero" rule.
- **Not done** (out of scope or no data):
  - Flood susceptibility layers. There is no verified flood dataset, and a terrain-based guess would need a hydrologically corrected DEM. The audit is in `flood_water_intelligence.md`.
  - NDVI and vegetation change. There is no Sentinel-2 band access without a keyed service. Reasons in `vegetation_landcover_intelligence.md`.
  - BMKG: no documented open API for gridded data.
  - WebGIS, AI, new authentication, Google Sign-In: out of scope by the brief.
