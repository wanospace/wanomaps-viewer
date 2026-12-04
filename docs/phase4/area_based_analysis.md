# WanoMaps — area-based analysis (Phase 04)

## How a user gets there

There are two routes to the area report:
- **A project polygon:** Map → tap a polygon of a WMP project → identify sheet → **Area report: fire, rainfall, terrain**.
- **A drawn polygon:** Map → Draw (or Measure) a polygon → save → open it → the same button.

So the flow from the brief is complete:
- Dashboard (Map intelligence: switch on fire and rainfall)
- Map
- Spatial selection (tap or draw a polygon)
- Analysis
- Result (the report, with source and time for each figure)

## Contents of the report

| Section | Figures | Data kind | Source line shown |
|---|---|---|---|
| Area | ellipsoidal area, perimeter | measurement | — (Phase 03 method, checked against QGIS) |
| Fire detections | inside / within 1 km / within 5 km, nearest distance | observation | NASA FIRMS, window, download time ("data from 09:12 (5 min ago)"), "not confirmed fires" |
| Rainfall | month mean, range, % of normal | observation | CHIRPS v3, month, number of cells or "cell under the centre" |
| Terrain | lowest, mean, highest elevation; mean and largest slope | reference | Terrain Tiles SRTM, number of samples, canopy note |

## Rules

- **Not loaded is not zero.** When fire detections or monthly rainfall are not switched on, the section says "… is not loaded" and how to load it. When a source failed, the section shows its error.
- **Deterministic.** All figures come from the pure functions in `lib/intel/analysis.dart`:
  - `fireExposure`
  - `gridStats`
  - `samplePoints`, `terrainStats`

  They use the data the app already holds. The same inputs give the same numbers, and no LLM is involved.
- **Off the UI thread.** Fire and rainfall statistics run in `compute`. DEM reading is asynchronous.

## Method details

- **Distances:** point to the nearest polygon edge, in a local plane around the point scaled by the WGS 84 radii at its latitude. Against QGIS on the owner's block: 465.6 m, equal to QGIS. A point inside the polygon has distance 0.
- **Real-data check:** the counts inside / within 1 km / within 5 km equal QGIS (0 / 2 / 11 for block A33). The 474 detections inside the largest permit also equal QGIS. See `testing_report.md`.
  - shortcut: above 50 million point × edge pairs, only "inside" is counted, and the 1 km and 5 km boxes show "too large to measure". This affects only permits with hundreds of thousands of vertices.
- **The 5 km search box:** points outside the polygon's bounding box padded by 5 km are skipped before any distance is computed.
- **Rainfall and terrain:** see `rainfall_weather_intelligence.md` and `terrain_intelligence.md`.

## Selection methods

| Method | Status |
|---|---|
| Select an existing polygon (WMP project) | done |
| Draw a polygon | done (drawn and measured polygons) |
| Project boundary | done when the project has a boundary layer (it is a polygon like any other) |
| Imported polygon (KML, GeoJSON) | **not yet**: tapping an imported file's polygon does not open an identify sheet today. Phase 05. |

## Caching and offline use

- **No separate cache for the report.** It is recomputed from cached inputs, so it never shows an old result as new:
  - the FIRMS copy (kept 20 min, and kept offline with its time)
  - the CHIRPS byte ranges
  - the DEM tile files
- **Offline sources are named.** When FIRMS comes from the offline copy, the report shows the provider message "Offline — showing the last downloaded data." and the download time.

## Tests

`test/unit/analysis_test.dart`, 12 tests:
- daily counts, including empty days and a window over midnight
- confidence split
- cumulative 1 km / 5 km counts
- nearest distance east–west (556.6 m for 0.005° of longitude at the equator) and north–south (552.9 m for 0.005° of latitude), on the WGS 84 ellipsoid
- grid mean and % of normal
- polygon smaller than a cell
- slope of a plane
- missing heights
- sample points
- metre offsets
