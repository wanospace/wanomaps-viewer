# WanoMaps — Phase 04 changelog

Plan: [phase4_implementation_plan.md](phase4_implementation_plan.md). The owner approved all of Phase 04 in advance on 5 December 2026 ("lanjut phase 4 dan tanpa minta persetujuan"), so the plan was carried out without the approval stop.

| Task | Problem | Change | Files | Checks | Status |
|---|---|---|---|---|---|
| Audit | — | Six step-1 documents. Live check of all 11 connectors. Screenshots of the release build. | `docs/phase4/*` | — | Completed |
| U1 Design system | No spacing or type scale; colours chosen per screen | `WanoColors` (light/dark, semantic + analytic), type scale, `Space`, component themes | `app/theme.dart` | analyze, all tests | Completed |
| U2 Components | The same idea drawn differently on each screen | `SectionLabel`, `Panel`, `SheetHeader`, `Tag` (replaces `KindTag`), `MetaRow`, `StatValue`, `StateMessage`, `MiniBarChart`, `MapControlGroup` | `app/ui.dart` | used on every changed screen | Completed |
| U3 Map workspace | 10 floating buttons | Three control groups and a More menu. Flatter search bar, pills, coordinate chip and toolbar. | `map/map_screen.dart`, `map/map_hud.dart` | emulator, light/dark/tablet | Completed |
| U4–U5 Intelligence and details | Long list; invisible filter labels; flat details | Area and period panel, category icons, compact rows, sectioned details. **Defect fixed:** filter chip labels. | `intel/intel_sheets.dart` | emulator | Completed |
| U6 Layer panel | Dense list | Sheet header, labelled panels | `map/layer_panel.dart` | emulator | Completed |
| U7 Workspace | Library had no shortcuts, search or sort | Renamed Workspace; shortcuts, sort, search, tags, recent field activity, empty state | `projects/projects_screen.dart`, `app/app.dart`, `map/map_screen.dart` (intelligence request) | emulator | Completed |
| U8 Settings, print, identify | Different styles | Shared section labels and panels; identify sheet with Measures and Attributes panels | `app/settings_screen.dart`, `print/print_sheet.dart`, `map/feature_sheet.dart` | emulator | Completed |
| A1 Fire trend | Layers only, no answers | Detections per local day and by confidence in the FIRMS details | `intel/analysis.dart`, `intel/intel_sheets.dart` | unit tests; emulator with live data | Completed |
| A2 Area report | No statistics per area | Fire inside / ≤ 1 km / ≤ 5 km and nearest; CHIRPS mean, range, % of normal; DEM elevation and slope. Each with data kind, source and time. "Not loaded" is not zero. | `intel/analysis.dart`, `intel/area_report_sheet.dart`, `map/feature_sheet.dart`, `userdata/annotation_sheets.dart` | 12 unit tests; equal to QGIS and GDAL on real data; emulator | Completed. Imported polygons not yet. |
| A2 fix | Nearest distance 468 m against QGIS 465.6 m | WGS 84 radii instead of a sphere; 5 km search box made exact | `intel/analysis.dart` | north–south test; 465.6 m equal to QGIS | Completed |
| A2 speed | 7.4 s for the 597k-vertex permit | Rings packed into typed arrays | `intel/analysis.dart` | 1.6 s; 474 inside, equal to QGIS | Completed |
| Tests | The i18n test skipped every text containing "n" | Pattern fixed | `test/unit/i18n_test.dart` | 169 tests pass | Completed |
| Release | — | 0.18.0+24, What's new; Phase 04 documents | `pubspec.yaml`, `app/app_info.dart`, `app/whats_new.dart`, `docs/phase4/` | release build signed with the release key; emulator | Completed. Physical phone not tested. |

**Not done, with reasons:**
- flood susceptibility (`flood_water_intelligence.md`)
- NDVI and land-cover shares (`vegetation_landcover_intelligence.md`)
- daily rainfall and BMKG (`rainfall_weather_intelligence.md`)
