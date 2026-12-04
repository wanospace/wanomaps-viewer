# WanoMaps — Phase 03 changelog

Plan: [phase3_feature_audit.md](phase3_feature_audit.md), approved 4 December 2026 (all of P1–P9, executed in order without stopping for approval).

| Task | Problem | Change | Files | Checks | Status |
|---|---|---|---|---|---|
| P1 Area and perimeter | Tapping a WMP polygon showed no area. Holes were not subtracted. The area formula used the plain latitude on the authalic sphere, which overstates areas near the equator by about 0.45 %. | `polygonMeasure()` handles Polygon and MultiPolygon: holes are subtracted, and every ring counts in the perimeter (as in QGIS). Areas use the **authalic latitude**, an exact equal-area mapping of the WGS 84 ellipsoid. The identify sheet shows "Area … ha · Perimeter …" for WGS 84 geometries. | `geo/geodesy.dart`, `map/feature_sheet.dart`, `i18n_id_data.dart` | `spatial_test.dart` (holes, multipolygon, ellipsoid value). `tools_test` expectation corrected: the old value disagreed with its own comment. **QGIS comparison** on 990 real polygons from the owner's package: worst area difference 0.0014 %, worst perimeter difference 0.0002 %, totals equal. | Completed. On-screen look checked at release. |
