# WanoMaps — PDF and export improvements (Phase 03)

## Printed PDF

### UTM grid (P6)

Print options have **Grid: Degrees / UTM**. The choice defaults to UTM when the user's coordinate format is UTM.

- **Zone:** the zone of the map centre, named on the sheet: "UTM zone 50S (WGS 84), every 5 km".
- **Spacing:** round values from 10 m to 100 km, about 5–6 lines across the map.
- **Drawing:** UTM lines are not straight on the Web Mercator image, so each line is sampled at 25 points and clipped to the map frame.
- **Labels:** "515 000 mE" and "9 945 000 mN", where the lines meet the frame edges.
- **Equator:** northings stay continuous across it. In a southern zone, values north of the equator run past 10 000 000 m; in a northern zone, values south of it go negative. Kalimantan straddles the equator, so this matters.
- **Checks:** unit tests convert line positions back and get their UTM value within 1 cm. A rendered sheet was inspected visually.
- **Not done:** maps that span two UTM zones get only the centre zone's grid, and the zone is named.

### Layer opacity in print (P7)

The opacity chosen in the layer panel is part of the style used for printing, so the PDF shows what the screen shows.

### Georeferencing

Unchanged since Phase 02: ISO 32000 viewport, EPSG:3857. Checked again in P5: all PDF maps from earlier rounds load in QGIS as georeferenced rasters.

## Data export (GeoJSON, KML, KMZ, GPX)

### Checked in QGIS (P5)

Full matrix in `gis_interoperability_report.md`. In short:
- All four formats open in EPSG:4326 with exact coordinates and valid geometry.
- Special characters round-trip.
- Area, perimeter and length are equal to QGIS's ellipsoidal values.

### Changes

- **KML/KMZ:** now write `length_m`, `area_m2` and `perimeter_m` as `ExtendedData` (P5). Before, only GeoJSON had them. Tracks get `kind=track`, `length_m` and `points`.
- **User fields (P8):**
  - GeoJSON: a property each.
  - KML/KMZ: `ExtendedData`.
  - GPX: `name: value` lines in `desc`, because GPX has no field slot.
  - A name that clashes with one of the app's fields (`name`, `kind`, …) is exported as `attr_<name>`.
- In QGIS, GDAL's LIBKML reader turns spaces and dots in KML field names into `_` (`No. HGU` → `No__HGU`). The values are kept.

## Not done

- Shapefile export (see the Phase 03 audit, §3).
- A print preview frame on the map.
