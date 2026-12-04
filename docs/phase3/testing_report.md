# WanoMaps — Phase 03 testing report

Version 0.17.0+23. Automated tests, PC checks against QGIS, emulator checks and physical-phone checks are kept apart. **No physical phone was used in Phase 03.**

## 1. Automated (PC)

- `flutter test`: **157 passed, 5 skipped** (the skipped tests need files that are not in the repository).
- `flutter analyze`: 31 infos, all from before Phase 03. No warnings, no errors.
- New tests: `spatial_test.dart` (P1–P4), `print_test.dart` (P6), `userdata_test.dart` (P5, P8), `overlays_and_styles_test.dart` (P7).

## 2. Comparison with QGIS (PC, owner's real package)

The package was extracted on the PC and is never committed. QGIS used GEOS and ellipsoidal (WGS 84) measures.

| Task | Data | Result |
|---|---|---|
| P1 area, perimeter | 990 polygons | worst area difference 0.0014 %, perimeter 0.0002 % |
| P3 geometry check | 1,870 polygons | same verdict on all 1,870 (6 invalid) |
| P4 overlap area | 300 overlapping pairs | worst difference 0.0018 %, totals equal |
| P5 exports | GeoJSON, KML, KMZ, GPX, GeoPDF | all open in QGIS; matrix in `gis_interoperability_report.md` |
| P8 own fields | GeoJSON, KML | fields appear as columns; LIBKML renames `No. HGU` to `No__HGU` |

## 3. Emulator (Android 15, x86_64, release build signed with the release key)

The owner's real package (`Builder_v070.wmp`) was imported.

| Check | Result |
|---|---|
| Identify on a large permit polygon (SK_Kawasan) | area shown, red geometry warning shown, no overlap row (above the 20-million-pair limit, as designed). The sheet took **several seconds** to open. |
| Identify on Aresta_Plasma | "Area 5.14 ha · 51394 m²", "Perimeter 1.24 km", "Overlap with ILok_Plasma: 5.14 ha (100.0 % of this)". Same as QGIS. |
| Markers inside | a marker placed in the block is listed: "Markers inside 1 · Patok_A33". |
| Own fields | a marker field (Pemilik = Koperasi Sawit) is saved and shown in details. |
| Opacity slider | at 10 % the layer fades live on the map. |
| UTM print | zone 50N, every 100 m, labels correct. The faded layer prints faded. The PDF is georeferenced (EPSG:3857, square pixels). |

**Not checked on the emulator:** reordering imported files (it needs imported vector files, which the test setup did not have).

Test artefacts, not app bugs: the emulator's back key closed the marker form once, and keyboard swipes typed extra words into a marker name.

## 4. Physical phone

Not tested. The Phase 02 checklist (`docs/phase2/physical_device_test_checklist.md`) is still open. Add for Phase 03:
- time before the identify sheet opens on a large polygon
- the opacity slider
- reordering imported files
- a print with the UTM grid
