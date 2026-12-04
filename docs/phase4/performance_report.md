# WanoMaps — performance report (Phase 04)

**Where measured:** the development PC, in Dart JIT (test runner), on the owner's real package and the real FIRMS 7-day files (1,725 detections in Kalimantan, 5 December 2026). A phone in release mode is typically 2–4 times slower. **Phone timings were not measured.**

| Work | Input | Time (PC) | Where it runs |
|---|---|---|---|
| Fire exposure, plantation block | 118-vertex polygon, 1,725 points | 11 ms | `compute` isolate |
| Fire exposure, largest permit | 597,021 vertices, 1,725 points (474 inside; distances skipped above the cap) | **1.6 s** (7.4 s before packing the rings into typed arrays) | `compute` isolate |
| DEM sample grid | block / permit | 3 ms / 200 ms | UI isolate (light) |
| DEM heights for the report | 18 samples × 3 heights; 1–4 tiles | first time: one tile download each (~50 KB); then from file cache | async |
| CHIRPS cell statistics | cells in the polygon's bounding box | under 1 ms for a block | `compute` isolate |
| Daily fire counts | 1,725 points, 8 days | under 1 ms | UI (in the details sheet) |

## Map screen

- **Fewer floating widgets:** 3 groups (8 cells) instead of 10 separate buttons. There are fewer shadows to paint over the map.
- **Rendering unchanged:** no change to MapLibre layers, sources or the style build.

## App size

| Build | Before | After |
|---|---|---|
| arm64 release APK | 37.1 MB | 37.2 MB |

No new dependency and no font asset was added.

## Open

- Measure the area report on the large permit on a mid-range phone. Expected: 3–6 s, with a loading state and the map responsive.
- A spatial index (GeoPackage R-tree, or a grid over the edges) would make large-permit distances possible. See `phase5_recommendations.md`.
