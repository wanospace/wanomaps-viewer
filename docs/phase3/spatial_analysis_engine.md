# WanoMaps — spatial analysis engine (Phase 03, P1–P4)

Pure Dart, no geometry dependency. Files: `lib/geo/geodesy.dart` (measurements) and `lib/geo/spatial.dart` (tests and overlap).
Coordinates are `[lon, lat]` on WGS 84, as in GeoJSON. Identify shows a measurement only for geometries in EPSG:4326, which is what Builder exports. Any other CRS shows no number rather than a wrong one.

## Functions

| Function | What it does | Method |
|---|---|---|
| `distance`, `lineLength`, `perimeter` | Ellipsoidal length | Vincenty inverse on WGS 84; great circle as a fallback for the rare non-converging case |
| `ringArea` | Area of one ring | Spherical excess on the authalic sphere through the **authalic latitude**: an exact equal-area mapping of the ellipsoid. Equivalent to the shoelace formula in a cylindrical equal-area projection. |
| `polygonMeasure` | Area and perimeter of a Polygon / MultiPolygon | Holes subtracted from the area. Every ring counts in the perimeter, as in QGIS. |
| `equalAreaXY` | `[lon, lat]` → metres on that equal-area projection | Used by the overlap computation |
| `pointInPolygon` | Point inside a Polygon / MultiPolygon | Even–odd ray test. Respects holes; works with open or closed rings. |
| `geometryProblems` | Why an area may be wrong | Rings with fewer than 3 distinct points; rings whose non-adjacent edges cross or touch. Uses a sort-by-x sweep. |
| `overlapArea` | m² of polygon A inside polygon B | Green's theorem: the shoelace sum over the pieces of A's edges inside B and of B's edges inside A. Shared collinear edges count once. No clipped polygon is built. |

**Area is never computed from raw degrees.**

## Accuracy against QGIS

All comparisons used the owner's real package, QGIS on the PC, the ellipsoid EPSG:7030 and GEOS.

| Check | Sample | Result |
|---|---|---|
| Area (P1) | 990 polygons, 5 layers | worst difference 0.0014 %, totals equal |
| Perimeter (P1) | same | worst difference 0.0002 % |
| Validity (P3) | all 1,870 polygons | same verdict as GEOS `isGeosValid` on all 1,870 (6 invalid, all "ring self-intersection") |
| Overlap area (P4) | 300 overlapping pairs from different layers | worst difference 0.0018 % (0.0003 m²), totals equal (6,233,105.5 m²) |

## Defects found by these comparisons

1. **Area too large by about 0.45 % near the equator** (the plain latitude was used on the authalic sphere). Fixed in P1 by using the authalic latitude.
2. **Self-intersection check far too slow.** The first version was O(n²) and took 37 s on the real package. Replaced in P3 by a sweep; the largest feature (597,021 vertices) now takes 0.84 s on the PC.
3. **Overlap wrong where two layers share a boundary digitised twice** (copies about 1 mm apart): one pair gave 3.2 km² instead of 1,066 m². Two causes:
   - Pieces were judged "on the edge" with a midpoint tolerance, which gave different answers in the two passes.
   - Absolute coordinates of about 1.3 × 10⁷ m turned any unclosed loop into a large area.

   Fixed in P4: the edge rule now applies only to truly collinear edges, and the computation works around a local origin. Guarded by a unit test.

## Limits (not done)

- **No buffer, union, difference or clip.** These need a clipped geometry: a polygon clipping library or our own Greiner–Hormann. Proposed for Phase 04.
- `overlapArea` assumes valid polygons and returns null above 20 million edge pairs (`shortcut:` comment in the code).
- `geometryProblems` does not check holes that cross their outer ring, or parts of a multipolygon that overlap.
- "Markers inside" covers the user's markers. Track points and points of imported files are not included yet.
- Inside/outside is decided on `[lon, lat]` directly. That is exact for field-sized polygons but not for polygons spanning hundreds of kilometres, where edges are geodesics.
