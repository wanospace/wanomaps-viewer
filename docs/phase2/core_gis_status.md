# WanoMaps — core GIS status (end of Phase 02)

Version 0.16.x, 4 December 2026.
- **U** = automated test.
- **E** = checked on the Android emulator.
- **Phone** = requires physical device verification. No phone checks were made in Phase 02.

| Feature | What it does | Evidence | Status |
|---|---|---|---|
| Open WMP projects | Reads the `.wmp` package: manifest, GeoPackage vectors, rasters, styles. Reports every problem in the package. | `wmp_core_test.dart` (11), `import_test.dart` (8), fixtures in `test/fixtures` | Completed |
| WMP import safety | A uid with `..` or `/` is refused (T 0.15.3). A package with errors is not installed and never replaces a good copy (T4). | `import_test.dart`: both tests fail without the fix | Completed |
| Open PDF maps / GeoPDF | Reads the georeferencing in PDF maps and places them on the map | `geopdf_test.dart` (6), E | Completed |
| Overlays | GeoJSON, KML, KMZ, GPX; raster MBTiles as an offline basemap | `overlays_and_styles_test.dart` (7), E | Completed |
| Shapefile | Not supported. The claim in About was removed (T3), approved by the owner. | i18n test | Not implemented (by decision) |
| Basemaps | Online basemaps, terrain, Sentinel-2, offline raster MBTiles | E | Completed |
| Coordinates | WGS 84 degrees, DMS, UTM (both ways) | `utm_test.dart` (5) | Completed |
| Measure distance / area | Lines, areas, and the closing side of a polygon | `tools_test.dart` (5) | Completed |
| Draw markers, lines, areas | Saved per user, with colours, notes and photos | `userdata_test.dart` (18) | Completed |
| Export | GPX, KML, KMZ of markers, lines, areas and tracks | `userdata_test.dart` | Completed |
| Place search | Nominatim (OpenStreetMap) | `place_name_test.dart` (2) | Completed |
| Route | Valhalla (FOSSGIS server), credited on screen | not re-checked in Phase 02 | Completed (Phase 01) |
| Print to GeoPDF | A4/A3, portrait/landscape. Includes title, legend, scale, scale bar, north arrow, degree grid, CRS, credits. The PDF is georeferenced in EPSG:3857. | `print_test.dart` (13); GDAL reads the georeference; E (about 5 s) | Completed. T8: a failed government layer is no longer in the legend or credits. Print on a phone needs a phone check. |
| Layer order | Only the switch "Draw below my maps". Full ordering is deferred to Phase 04 (see plan §3). | `print_test.dart` (order on paper) | Partially implemented (by decision) |
| Google sign-in | Hidden behind `kGoogleSignInEnabled = false`. The code and Supabase setup are kept. | E (button hidden) | Not implemented (disabled, reversible) |
| Email account | Supabase sign-in, profile, account deletion | `member_limits_test.dart` (4, limits); RLS reviewed in the Phase 01 audit | Completed. The Redirect URL is still to be allow-listed by the owner. |

## Known limits

- Print scale is true only along the centre line of the map (Mercator). The sheet says so.
- Elevation comes from a coarse DEM (about 30 m, top of canopy). GPS altitude is shown only when the user turns it on (T7).
- MapLibre map rendering cannot be unit-tested. Map behaviour is checked on the emulator only.
