# WanoMaps — terrain intelligence (Phase 04)

## Sources

| Dataset | Use |
|---|---|
| Terrain Tiles on AWS (Terrarium PNG; SRTM about 30 m in Kalimantan) | hillshade basemap (on the phone), track elevation profile (since Phase 02), **area terrain statistics (new)** |
| OpenTopoMap | contour basemap |

## New: terrain over a polygon (area report)

### Method

1. **Sample points.** Up to 36 sample points are placed on a regular grid inside the polygon (`samplePoints` in `lib/intel/analysis.dart`). A polygon too small for the grid gets at least one point.
2. **Heights.** For each point, the height is read from the DEM (`DemSampler.heightAt`, bilinear between pixels, zoom 12, about 38 m pixels). Two more heights are read 60 m to the east and 60 m to the north.
3. **Slope.** `slopeDegrees`: `atan(√((Δz_east/60)² + (Δz_north/60)²))`.
4. **Statistics** (`terrainStats`): lowest, mean and highest height; mean and largest slope over the samples. Samples without a height are left out, and they are never counted as 0.

### Performance and offline use

- **Caching:** DEM tiles are cached as files (`dem-12-x-y.png`). A plantation block uses 1–4 tiles. A second report on the same area works offline.
- **No tiles:** with no connection and no cached tile, the report shows "No elevation data" with a **Try again** button. No numbers are shown in that case.

### Limitations, as stated in the report

- **Canopy:** in forest and plantations, SRTM measures the top of the canopy, not the ground. Heights can be 10–30 m above the ground, and slopes at block edges can look steeper than they are.
- **Sampling:** this is a sample grid, not every DEM cell (marked `shortcut:` in the code). It is enough for a range and a mean over a block. For a large permit it is a coarse summary.
- **Aspect:** aspect is not shown. Over the sample grid of a block it would be a mean of directions, which says little.

### Tests

`test/unit/analysis_test.dart`:
- slope of a known plane (5.71° for 10 m over 100 m)
- missing heights left out
- sample points inside the polygon
- metre offsets
