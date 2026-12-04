# WanoMaps — Phase 04 recommendations

Ordered by field value and by what Phase 03 has made possible.

## 1. Must do first

1. **Physical phone checks.** The Phase 02 checklist (`docs/phase2/physical_device_test_checklist.md`) is still open: background tracking, GPS accuracy, camera, print and import on real devices. Add the Phase 03 items:
   - identify on a large polygon (time before the sheet opens)
   - the opacity slider
   - reordering imported files
   - a print with the UTM grid
2. **Owner settings still open from Phase 02:** the Supabase Redirect URL, leaked-password protection, and keystore backups. These are owner actions, not code.

## 2. Spatial analysis

3. **Clipped geometries: buffer, intersection shape, union, difference.**
   - Phase 03 computes overlap *area* without building the shape.
   - Showing the overlap on the map, or buffering a river by 50 m, needs a polygon clipper. Choose between a pure-Dart package (check licence, maintenance and tests, and name it before adding) and our own Greiner–Hormann with the degeneracy handling learned in P4.
   - Test against GEOS on the real package, as in Phase 03.
4. **Spatial index for identify and overlaps.** Read the GeoPackage R-tree. Needed above about 10,000 features, and for "which blocks does this permit touch" across a whole layer.
5. **Points inside, extended:** track points and points of imported files, not only the user's markers.

## 3. Map and print

6. **Print preview frame** on the map before creating the PDF.
7. **UTM grid across two zones:** draw both zones' grids, or warn when the map crosses a zone edge.
8. **Remember layer opacity per project** (it is session-only today, like visibility). Do it together with remembering visibility, so the two behave the same.

## 4. Data exchange

9. **Import and export round trip in the app.** Phase 03 checked the exports in QGIS. Re-importing the app's own exports should keep the user fields.
10. **Shapefile**, only if a client asks for it.
11. **Builder:** optionally write each polygon's ellipsoidal area at export, so the Viewer can cross-check it (see `wmp_compatibility_report.md`).

## 5. UI/UX

12. **The UI/UX redesign brief**, deferred since Phase 02. Phase 03 added controls inside existing sheets only. The redesign should give the layer panel and the identify sheet a clearer structure: tabs for attributes, measurements and documents.

## Not recommended

- Replacing MapLibre or rewriting the style translator: no field need found.
- WebGIS or AI features: outside the current scope.
