# WanoMaps — Phase 04 testing report

Version 0.18.0+24. Automated tests, PC comparisons, emulator checks and physical-phone checks are kept apart. **No physical phone was used in Phase 04.**

## 1. Automated (PC)

- `flutter test`: **169 passed, 5 skipped.** Phase 03 had 157 passed.
- **New `analysis_test.dart` (12 tests):**
  - daily counts, including empty days and a window across midnight
  - confidence split
  - cumulative 1 km / 5 km counts
  - east–west and north–south distances on WGS 84
  - CHIRPS mean and % of normal
  - polygon smaller than a cell
  - slope of a plane
  - missing heights
  - sample points
  - metre offsets
- **Fixed `i18n_test.dart`.** Its pattern skipped every text containing the letter "n", so most texts were never checked. It now checks all `tr()` texts and passes.
- `flutter analyze`: no errors or warnings, 33 infos (Material import deprecations).
- **Live data sources** (`connectors_live_test.dart`, `WANOMAPS_LIVE=1`): all 11 connectors OK on 5 December 2026.

## 2. Comparison with QGIS and GDAL (PC, owner's real package, same FIRMS files)

| Check | App | Reference | Result |
|---|---|---|---|
| Aresta_Plasma A33: detections inside / ≤ 1 km / ≤ 5 km (7 days) | 0 / 2 / 11 | QGIS GEOS in UTM 50N: 0 / 2 / 11 | equal |
| Nearest detection to that block | 465.6 m (test runner), 466 m (emulator) | QGIS 465.4 m in UTM (465.6 m after the UTM scale factor) | equal. The first version gave 468 m (spherical radius) and was changed to WGS 84 radii. |
| Detections inside the 597,021-vertex permit | 474 | QGIS prepared GEOS `intersects`: 474 | equal |
| CHIRPS October 2026 at the block | 70 mm | GDAL read of the same COG cell: 69.8 mm | equal |

## 3. Emulator (Android 15, x86_64, release build)

The checks used the owner's real package. FIRMS (7 days) and CHIRPS were switched on with live data.

| Check | Result |
|---|---|
| Map: three control groups; More menu opens print, zoom to data, clean map | ok |
| Map intelligence: area and period panel, filter chip labels visible (defect fixed), category icons, FIRMS row "1725 detections · 7 days · data from 00:30" | ok |
| FIRMS details: detections per day (8 bars, peak 339), 30 high / 36 low confidence, source notes | ok |
| Identify on Aresta_Plasma: Measures panel (5.14 ha, 1.24 km, marker inside, 100 % overlap), Area report button, Attributes panel | ok |
| Area report: fire 0 / 2 / 11, nearest 466 m; rainfall 70 mm, "smaller than one CHIRPS cell", "normal not loaded"; terrain 105 / 116 / 127 m, slope 6.7° mean, 12.9° steepest, 18 samples | ok |
| Identify on the large permit: geometry warning, measures | ok |
| Workspace: shortcuts (continue map opens the project), sort, project tags | ok |
| Dark theme: map, intelligence, layers, Workspace, Settings | ok, consistent |
| Tablet size 1600 × 2560: map, Workspace | ok (panels full width) |

**Not checked on the emulator:**
- the area report with no connection (the code path is the `StateMessage` offline state)
- a drawn polygon's report (same sheet as the WMP polygon)
- reordering imported files (open since Phase 03)

## 4. Physical phone

Not tested. Add to the open checklist (`docs/phase2/physical_device_test_checklist.md`):
- area report timing on a block and on a large permit
- the new map controls with gloves, outdoors
- dark mode in sunlight
- offline area report after one online run (DEM tiles cached)
