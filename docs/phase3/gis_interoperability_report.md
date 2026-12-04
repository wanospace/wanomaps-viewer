# WanoMaps — GIS interoperability report (Phase 03, P5)

Date: 4 December 2026. Checked with **QGIS on the owner's PC** (GDAL/OGR drivers GeoJSON, LIBKML, GPX, PDF; GEOS validity; `QgsDistanceArea` on the WGS 84 ellipsoid, EPSG:7030).
These are automated checks on files produced by the app's own export code. They are not checks on a physical phone.

## Method

1. The app's export functions (`toGeoJson`, `toKml`, `toKmz`, `toGpx` in `lib/userdata/export.dart`) wrote one sample set:
   - two markers, one with `&`, `"`, `<`, a line break and accented letters in its name, description and notes
   - one line and one polygon
   - one track with a pause, so two segments, with elevations
2. QGIS opened each file. The checks compared:
   - coordinates
   - geometry type and validity
   - CRS
   - attributes
   - QGIS's own ellipsoidal measurements
3. The GeoPDF files exported earlier by the app on the emulator were opened as rasters in QGIS.

## Matrix

| Check | GeoJSON | KML | KMZ | GPX |
|---|---|---|---|---|
| Opens in QGIS (driver) | yes (GeoJSON) | yes (LIBKML) | yes (LIBKML) | yes (GPX) |
| CRS | EPSG:4326 | EPSG:4326 | EPSG:4326 | EPSG:4326 |
| Coordinates equal to the source (7 decimals) | yes | yes | yes | yes |
| Geometry valid (GEOS) | 5/5 | 5/5 | 5/5 | 9/9 |
| Polygon stays a polygon | yes | yes | yes | **no**: GPX has no polygon type, so it is written as a closed route (by design, documented in the code) |
| Paused track = 2 parts | MultiLineString | MultiLineString | MultiLineString | 2 `trkseg` |
| Track elevation | not written | written as 0 | written as 0 | **kept** (`ele`) |
| Name with `& " < >`, line break, é ñ | exact | exact | exact | exact |
| Description and notes | separate fields | merged in `description` | merged | merged in `desc` |
| Category | `category` | `category` | `category` | `type` |
| Area, perimeter, length | `area_m2`, `perimeter_m`, `length_m` | **added in P5** | **added in P5** | not available in GPX |
| Area compared with QGIS | 1230862.5 m² = QGIS 1230862.5 m² | same value | same value | — |
| Perimeter / length compared with QGIS | 4437.79 / 2218.90 m, equal | equal | equal | route length equal |
| Times | ISO 8601 UTC | `TimeStamp` | `TimeStamp` | `time`, read by QGIS as date-time |

## Defect found and fixed

- **KML/KMZ had no measurements, and the track had no `kind`.** QGIS showed area, perimeter and length only for GeoJSON.
  - KML now writes `length_m`, `area_m2` and `perimeter_m` as `ExtendedData`, with the same values as GeoJSON.
  - The track gets `kind=track`, `length_m` and `points`.
  - Re-checked in QGIS: the fields are present and equal to GeoJSON.
  - Guarded by a unit test in `test/unit/userdata_test.dart`.

## User fields (P8)

Markers and drawings can carry the user's own fields (for example `Pemilik`, `No. HGU`). In QGIS:
- **GeoJSON:** each field is a column under its own name.
- **KML/KMZ:** each field is a column as well. GDAL's LIBKML reader renames `No. HGU` to `No__HGU` (spaces and dots become `_`); the value is kept.
- **GPX** has no field slot, so the fields are written into `desc` as `name: value` lines.

A field named like one of the app's own (`name`, `kind`, …) is exported as `attr_<name>` so that it hides nothing.

## GeoPDF

Six PDF maps from earlier rounds load in QGIS. Four were made by the app on the emulator and two by the print unit test. All of them load as **georeferenced rasters in EPSG:3857**, at the right place over East Kalimantan.

**Pixel shape.** In two of the files (`print_landscape`, `print_portrait`) the x and y pixel sizes differ by about 20 %. Those two are **not app output**. They are written by the unit test `test/unit/print_test.dart`, which stretches a fixed 20 × 14 km extent into both frame shapes (found in P6). The PDFs made by the app (`print160`, `device*.pdf`) have square pixels, because the app sizes the extent to the frame.

## What is not claimed

- **No "full QGIS compatibility".** Only these four formats, this sample set and this QGIS version were tested.
- **Shapefile:** no reader and no writer.
- **WMP** is written by Builder, not by the Viewer. See `wmp_compatibility_report.md`.
- **Import** of these files back into the app was tested in earlier phases (fixtures), not in this round.
