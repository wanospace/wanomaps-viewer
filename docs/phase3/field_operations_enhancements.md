# WanoMaps — field operations enhancements (Phase 03)

## Own fields on markers and drawings (P8)

The edit form of a marker, line or polygon has a **Fields** section. Each row is a name and a value, for example `Pemilik` and `PT Sawit`. Rows can be added and removed.
- Name: up to 40 characters. Value: up to 200 characters.
- A row with an empty name is dropped when saving. The order of the rows is kept.
- The fields are shown in the details sheet under Notes.
- They are exported: GeoJSON properties, KML `ExtendedData`, and in GPX as `name: value` lines in the description. Details are in `pdf_and_export_improvements.md`.

**Compatibility of the stored file** (`annotations.json`):
- A new `attributes` key, written only when a marker has fields. Files without fields stay byte-for-byte the same.
- Files from older versions load unchanged.
- An older app version that opens a newer file keeps `attributes` untouched through its unknown-key passthrough (`extra`); it simply does not show the fields.

## Markers inside a drawn polygon (P2)

The details sheet of a polygon drawn in WanoMaps lists the markers inside it. The same applies to WMP polygons in identify. A drawn polygon that crosses itself gets the warning "Geometry has errors: area may be wrong" (P3).

## Not changed in Phase 03

- GPS, tracking and camera. The Phase 02 physical-phone checklist is still open: background tracking, GPS accuracy and the camera on real devices.
- Marker categories are still a fixed list. Own fields cover most needs for extra information.
