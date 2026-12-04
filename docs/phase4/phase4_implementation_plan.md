# WanoMaps — Phase 04 implementation plan

The owner approved the whole of Phase 04 in advance (5 December 2026). The plan below is carried out in this order. UI/UX work and analytics work are listed separately.

## 1. Current problems (summary)

- **UI:**
  - Ten floating map buttons.
  - No shared components or scales.
  - The intelligence catalogue is a long list with invisible filter labels.
  - The Library has no search, sort or shortcuts.
  - States (empty, loading, offline, error) are inconsistent.
- **Analytics:**
  - The app shows layers, not answers. There are no statistics per area, no fire trend, no rainfall figure for a block, and no terrain figures.

## 2. UI/UX tasks

| # | Task | Files |
|---|---|---|
| U1 | Design system: `WanoColors` (light/dark), type scale, `Space`, component themes | `app/theme.dart` |
| U2 | Shared components | new `app/ui.dart` |
| U3 | Map workspace: three control groups (layers · basemap · intelligence · more; compass · location; zoom). Print, "zoom to data" and clean map move to the More menu. Flat search bar, restyled pills, coordinate chip and toolbar. | `map/map_screen.dart`, `map/map_hud.dart` |
| U4 | Map intelligence: header with area and window, "Active now" block with provenance, categories with icon and analytic colour, fixed filter chips, dataset rows as compact rows | `intel/intel_sheets.dart` |
| U5 | Dataset details: header, tags, metadata as `MetaRow`s, limitations block | `intel/intel_sheets.dart` |
| U6 | Layer panel: `SheetHeader`, sections (project layers, imported files, WanoMaps data), compact rows | `map/layer_panel.dart` |
| U7 | Workspace (Library tab, renamed "Workspace"): shortcuts (open file, last map, map intelligence), search and sort of projects, sections, `StateMessage` empty state | `projects/projects_screen.dart`, `app/app.dart` |
| U8 | Settings, print sheet, field sheets: shared section labels and panels | `app/settings_screen.dart`, `print/print_sheet.dart`, sheets |

## 3. Analytics tasks

| # | Task | Files |
|---|---|---|
| A1 | Fire intelligence: daily detection counts for the window (local date), confidence split, chart in the FIRMS details | new `intel/analysis.dart`, `intel/intel_sheets.dart` |
| A2 | Area report for any polygon (WMP feature or drawn polygon). Each item names its source and time. "Not loaded" is never shown as 0. Items: area, fire detections inside / within 1 km / within 5 km and the nearest one; CHIRPS month mean, min, max and % of normal; elevation min / mean / max and mean slope from the DEM. | `intel/analysis.dart`, new `intel/area_report_sheet.dart`, `map/feature_sheet.dart`, `userdata/annotation_sheets.dart` |
| A3 | Offline behaviour: the report says which inputs came from the offline copy, with their time. DEM tiles are cached as files (existing). | as above |

Not implemented, with reasons in the module documents: flood susceptibility, NDVI and vegetation change, BMKG.

## 4. Dependencies

**None added.**
- Charts are drawn with `CustomPaint`.
- Statistics are pure Dart and run in a `compute` isolate where the input is large.

## 5. Regression risks

| Risk | Mitigation |
|---|---|
| Moving map buttons into a menu hides a feature | Every removed button is in the More menu with the same tooltip text. Checked on the emulator. |
| Theme changes alter widget sizes and break tests | Run the full test suite after U1. Keep touch targets at 44 px or more. |
| Renaming "Library" | Only the visible label changes. The tab index stays the same. |
| Area report blocks the UI | Geometry and statistics run in `compute`. DEM sampling is capped at 64 points. |
| Wrong statistics | Unit tests with hand-computed cases. Distances use the same geodesy as P1. |

## 6. Testing strategy

- After each step: `flutter analyze` and the full `flutter test` run.
- New unit tests for the analysis functions:
  - daily counts across the date line of the local zone
  - points inside and near a polygon
  - CHIRPS cells inside a polygon, including a polygon smaller than one cell
  - slope from a known plane
- Emulator, release build: before-and-after screenshots of each screen, in light and dark themes, plus a tablet-size layout check. Also: map interaction with the new controls, and an area report on the owner's real package.
- A physical phone is not available in this session; this is stated in the testing report.
