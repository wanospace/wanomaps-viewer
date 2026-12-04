# WanoMaps — Phase 03 feature audit and implementation plan

Date: 4 December 2026. Basis: `main` at `99a080f`, version **0.16.3**, the first release-signed build. 136 tests pass; CI is green.
Status: **proposal, waiting for the owner's approval.** No source code has been changed for Phase 03.

> **Note on the brief.** The Phase 03 brief says Phase 02 was a UI/UX redesign with a design system. In this repository Phase 02 was **stabilization and production readiness**; the UI/UX redesign brief was deferred by the owner ("core first, then UI/UX"). So there are no new Phase 02 components to reuse. Phase 03 reuses what exists: `app/theme.dart`, `StatusPill`, the bottom sheets and the layer panel. It adds no new visual style.

Labels used below:
- **Existing:** works today, with the evidence named.
- **Gap:** missing or defective.
- **Proposed:** the change suggested for Phase 03.

## 1. What exists today

### A. Map engine

| Area | Existing | Gap |
|---|---|---|
| WMP layers | Builder's layer tree with groups and order (`wmp_manifest.layerTree`); visibility per layer; QGIS styles translated, with labels (`style_translator.dart`) | No opacity per WMP layer |
| Imported layers (GeoJSON, KML/KMZ, GPX, PDF maps, MBTiles) | Shown, toggled and removed; names and identify work | No reordering between imported layers; no opacity; ordering among user layers is fixed |
| Data layers (Map Intelligence) | Opacity per layer; "Draw below my maps" switch; status pills | — |
| Identify | Tap → attributes of every layer hit, in tabs; yellow highlight; documents | **Area and perimeter of a tapped WMP polygon are not shown.** This is the most common field question ("how big is this block?"). |
| Coordinates | DD / DMS / UTM switch on the coordinate panel; search by coordinates | — |
| Large data | Display copy simplified at import above a vertex threshold (`simplify.dart`); identify reads exact geometry from the GeoPackage | No spatial index is used for identify (GeoPackage R-tree not read). Fine at 2,033 features; not measured above that. |

### B. Spatial analysis

| Capability | Existing | Accuracy |
|---|---|---|
| Distance | Vincenty on the WGS 84 ellipsoid (`geodesy.dart`) | Millimetre level |
| Area | Spherical excess on the authalic sphere | Under 0.5 % against the ellipsoid. Not computed from raw degrees. |
| Perimeter, bearing | Yes | Ellipsoidal |
| m², ha, km² | `formatArea` shows all three | — |
| UTM ↔ WGS 84 | `utm.dart`, tested | Sub-millimetre round trip |
| Polygons with holes and multipolygons | **Gap.** The area of drawn shapes uses the outer ring only. WMP polygons with holes have no area at all (see A). | — |
| Point-in-polygon, spatial selection | **Gap** | — |
| Buffer, intersection, difference, union, clip | **Gap.** No geometry library is installed. | — |
| Geometry validation | Builder reports invalid geometries at export (the real package has 6); the Viewer does not check | — |

### C. Field operations

| Area | Existing | Gap |
|---|---|---|
| GPS | Position, accuracy circle, smoothing, coordinate formats, compass heading-up | Physical phone checks pending (Phase 02 checklist) |
| Marking | Points (GPS, crosshair, UTM), lines and polygons; edit name, category, symbol, colour, description, notes; delete | No custom attribute fields; categories are a fixed list |
| Tracking | Start / pause / resume / stop; distance, duration, elevation profile; recovery after a crash; GPX/KML/KMZ/GeoJSON export | Background reliability on real phones not verified |
| Camera | Coordinate and time stamp, optional GPS elevation, EXIF GPS, orientation, gallery album, photo linked to marker, offline | Photo quality is fixed (JPEG 90); no quality setting |

### D. Print and export

| Area | Existing | Gap |
|---|---|---|
| PDF map | A4/A3, portrait/landscape, title, subtitle, legend, scale and scale bar, north arrow, degree grid, CRS block, credits | No UTM grid option (field teams in Kalimantan often use UTM 49S/50S); no print preview frame |
| GeoPDF | **Really georeferenced**: ISO 32000 viewport, EPSG:3857, verified with GDAL in Phase 02 | — |
| GeoJSON, KML, KMZ, GPX export | Yes (`export.dart`), unit-tested content | **Never opened in QGIS** as files; attribute round-trip not tested |
| Shapefile | No reader, no writer (claim removed in Phase 02) | — |

### E. WMP

| Area | Existing | Gap |
|---|---|---|
| Reading | Manifest, checksums, GeoPackage vectors, raster tiles, styles, documents; version check; safe import (hostile uid, broken package) | — |
| Saving / exporting WMP | Done by **Builder** (QGIS plugin), not the Viewer, by design | The Viewer cannot write WMP. That is correct for now. |
| Compatibility | Tested with Builder fixtures and the owner's real package (0 errors) | No test matrix across Builder versions |

### F. Interoperability

| Area | Existing |
|---|---|
| CRS | WGS 84 everywhere in the app. UTM for display. EPSG:3857 in GeoPDF. Builder reprojects to EPSG:4326 at export. |
| QGIS check | GeoPDF checked with GDAL. Other exports not checked in QGIS. |

## 2. Proposed tasks (one at a time, each reported)

Sizes: **S** < half a day, **M** about a day, **L** several days.

| # | Task | Change | Files | Risk | Size |
|---|---|---|---|---|---|
| **P1** | **Area and perimeter for every polygon** | One shared function for area and perimeter of Polygon / MultiPolygon **with holes subtracted**. Show it in the WMP identify sheet ("Area 12.43 ha · Perimeter 1.52 km") and use it for drawn shapes. Test against QGIS ellipsoidal area on the real package's blocks, through the QGIS connection on the PC. | `geo/geodesy.dart`, `map/feature_sheet.dart`, tests | Low | S–M |
| **P2** | **Point-in-polygon and "what is inside"** | From a tapped polygon (WMP block, drawn area, imported polygon): count and list the markers and track points inside, with a holes-aware ray test. This covers "markers inside an HGU polygon". Pure Dart, no dependency. | new `geo/spatial.dart`, identify sheet, tests | Low | M |
| **P3** | **Geometry validation on display** | Flag self-intersecting rings and rings with fewer than 3 points in identify ("Geometry has errors: area may be wrong"). The source is not changed. | `geo/spatial.dart`, identify | Low | S |
| **P4** | **Overlap area between two polygons** | "How much of block X lies inside permit Y": needs polygon intersection. **Decision needed:** (a) a well-tested pure-Dart clipping package, chosen after checking licence, maintenance and tests (the dependency is named before adding), or (b) write Greiner–Hormann ourselves (more code to own). Buffer, union and difference come later with the same tool. | `geo/spatial.dart`, one dependency or one new file | Medium | M–L |
| **P5** | **QGIS interoperability matrix** | Export markers, lines, polygons with attributes and a track to GeoJSON, KML, KMZ and GPX. Open each in QGIS (on this PC) and compare coordinates, attributes and geometry validity; fix what fails. A GeoPDF round-trip is included. | tests, `export.dart` only if a check fails | Low | M |
| **P6** | **UTM grid option on prints** | Choice between degree grid (now) and UTM grid with the zone written on the sheet. It reuses `utm.dart` and the existing grid drawing. | `print/*`, settings sheet | Low–medium | M |
| **P7** | **Opacity and order for imported layers** | Opacity slider per imported layer and per WMP layer, and move up/down for imported layers, inside the existing layer panel. No new design. Saved per project. | `layer_panel.dart`, `style_builder.dart`, `overlay_store.dart` | Medium (touches rendering and print order) | M |
| **P8** | **Marker attributes** | Free key/value fields on markers, kept in GeoJSON/KML export and shown in identify. Additive: the JSON gets a new key, and old files still load. | `annotation.dart`, sheets, `export.dart` | Low–medium | M |
| **P9** | **Docs and Phase 04 recommendations** | The 11 documents the brief lists, filled as tasks finish | `docs/phase3/*` | — | S |

**Suggested order:** P1 → P2 → P3 → P5 → P4 (after the decision) → P6 → P8 → P7 → P9.
Accuracy and data exchange come first, because they are what a GIS user trusts. Panel features come last because they carry the most UI risk.

## 3. Not proposed (and why)

- **Shapefile export.** A writer would need four files and a correct `.prj`; GeoJSON and KML already open in QGIS. Better: test GeoJSON in QGIS (P5). Shapefile only if a client requires it.
- **Writing WMP from the Viewer.** WMP is Builder's format. A Viewer writer would be a format change, which needs a versioned proposal first. Not needed for Phase 03.
- **Layer grouping or duplication for imported layers.** No field need found; it adds UI.
- **Changing MapLibre or the map engine.** Not needed.
- **CRS other than WGS 84 / UTM / EPSG:3857 for input.** Builder already reprojects to EPSG:4326, so the Viewer gets one CRS.

## 4. Decisions for the owner

1. Approve the order P1–P9, or remove items.
2. **P4 overlap analysis:** allow evaluating one pure-Dart clipping dependency (the name and licence are reported before adding), or write it ourselves, or skip P4 in this phase.
3. The UI/UX redesign brief from Phase 02 is still open. Keep it after Phase 03, as planned, or bring it forward.
