# WanoMaps — WMP compatibility report (Phase 03)

## Summary

Phase 03 did **not change the WMP format**, the reader or anything Builder writes.
- The Viewer still reads WMP and never writes it.
- Every Phase 03 feature only reads data already in the package: geometries from `data/vectors.gpkg` (exact, not the simplified display copy) and the manifest.

## What Phase 03 reads from a package

| Feature | Data read | Requirement |
|---|---|---|
| Area, perimeter (P1) | the tapped feature's geometry from the GeoPackage | SRS 4326. Builder reprojects at export; any other SRS shows no number. |
| Markers inside (P2) | same geometry, plus the user's markers (not in the WMP) | — |
| Geometry warning (P3) | same geometry | — |
| Overlap (P4) | the geometries of all features hit by the tap | SRS 4326 for both |
| Opacity (P7) | the map layers built from the manifest styles | none; works with any style the translator produces |

## Checks on real data

All checks used the owner's real package, from `vectors.gpkg`, which was extracted on the PC and is never committed:
- The GeoPackage geometries feed the QGIS comparisons in `spatial_analysis_engine.md`: 1,870 polygons, all in EPSG:4326.
- Builder's export report counts 6 invalid geometries. GEOS and the Viewer both flag 6, and they are the same 6 features in GEOS and in the Viewer. Builder's own list was not compared feature by feature.

The regression tests on Builder fixtures (`test/unit/wmp_core_test.dart`, `test/integration/import_test.dart`) pass unchanged. 157 tests pass in total.

## Data stored next to a WMP (not in it)

- Layer opacity: in memory for the session.
- Order of imported files: in each imported file's own `overlay.json`, outside any project folder.

The project folder and the `.wmp` file are not touched.

## Builder side

Nothing is needed from Builder for Phase 03. One suggestion for later (Phase 04): Builder could write each polygon's ellipsoidal area into an attribute at export, so the Viewer can cross-check it. Not required.
