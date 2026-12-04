# WanoMaps — UI/UX implementation report (Phase 04)

Version 0.18.0+24. The design system is specified in `design_system_proposal.md`.

**Screenshots:** before-and-after images (light theme) and the dark theme with the area report were sent to the owner with the release. They are not committed, because emulator screenshots can show client data.

## What changed, screen by screen

| Screen | Before (0.17) | After (0.18) | Files |
|---|---|---|---|
| **Design system** | One accent and a few radius tokens. Sizes and spacing chosen per screen. | `WanoColors` (13 semantic roles + 6 analytic colours, light and dark), a type scale, the `Space` scale (4–32), and theme-level styles for buttons, inputs, chips, segmented buttons, sliders, sheets, dialogs, menus, snackbars, tooltips and navigation. Shared components in `app/ui.dart`. | `app/theme.dart`, `app/ui.dart` |
| **Map workspace** | 10 round buttons in one column, a pill-shaped search bar with a shadow, coloured pill labels. | **Three control groups:** layers · basemap · intelligence · more; compass · my location; zoom in · out at the bottom right. Print, "zoom to data" and the clean map moved to **More**, a sheet with the same names. Flatter search bar (10 px radius, hairline border), flat status pills (neutral text, coloured icon), coordinate chip with tabular figures, neutral toolbar icons. | `map/map_screen.dart`, `map/map_hud.dart` |
| **Map intelligence** | Area and window as loose controls. Category headers in teal capitals. Filter chips without labels (defect). Each dataset a card. | Header with an "n on" tag. An **Area and period** panel that says what the period applies to. Search, then filter chips (labels fixed). Categories with an icon in their analytic colour and an "n on" tag. Datasets as compact rows inside one panel per category. Empty search result drawn as an empty state. | `intel/intel_sheets.dart` |
| **Dataset details** | One long list. | Header with category icon, data-kind tags, description. **Detections per day** (FIRMS). **On the map** panel with refresh. **About the data** (aligned label/value rows). **Limitations** as a list. | `intel/intel_sheets.dart` |
| **Identify sheet** | One text block of measures, plain attribute rows. | Layer tag, geometry warning, **Measures** panel, **Area report** button, **Attributes** panel (aligned rows), documents section. | `map/feature_sheet.dart` |
| **Area report** (new) | — | Header, method sentence, sections Area · Fire detections · Rainfall · Terrain. Each section has its data-kind tag, statistics in large tabular figures, and source lines. Loading, not-loaded, offline and error states use `StateMessage`. | `intel/area_report_sheet.dart` |
| **Layer panel** | Dense list, sections as list tiles. | Sheet header. Project, "My data" and "Created in WanoMaps" each as a labelled panel with a tag. Empty state component. | `map/layer_panel.dart` |
| **Workspace** (was Library) | Project cards and an "Open file" button that covered the last row. | **Shortcuts:** continue the last map, open file, Map intelligence. Projects with **sort** (last opened, name, size) and **search** (from 4 projects on). Tags (opened …, docs, offline tiles, import notes). Files and documents in panels. **Recent field activity** (last 5 markers and drawings; tap to show on the map). Empty state with an action. | `projects/projects_screen.dart`, `app/app.dart` |
| **Settings** | Own group style. | Same section labels and panels as the other screens; neutral icons. | `app/settings_screen.dart` |
| **Print sheet** | Stacked labels and selectors. | Sheet header, title field, one panel with Paper / Orientation / Grid rows. | `print/print_sheet.dart` |
| Field sheets (marker, track, weather, point data) | — | Restyled through the theme only. Their content was not restructured. | — |

## Checks

- `flutter analyze`: no warnings. The info count went from 31 to 33, from the material-import deprecation in the two new files (`ui.dart`, `area_report_sheet.dart`).
- `flutter test`: **169 passed, 5 skipped.**
- **Release build on the emulator** (Android 15, 1080 × 2400), with the owner's real package:
  - Light theme: map, More menu, intelligence, layers, Workspace, Settings, identify, area report, FIRMS details.
  - Dark theme: map, intelligence, layers, Workspace, Settings.
  - Tablet size (1600 × 2560, 280 dpi): map and Workspace lay out correctly.
  - Navigation: Workspace shortcut → map with project; Map intelligence shortcut → map and catalogue; recent activity → map target.
  - Map interaction: pan, tap identify, search to a coordinate. The new controls do not cover the centre crosshair.
- **Not checked:** a physical phone; landscape orientation; the field sheets in dark mode one by one.

## Known limits

- **Wide screens:** on tablets the panels stretch to full width. A maximum content width for wide screens is a Phase 05 item.
- **Settings subpages:** they keep plain list tiles under the new section labels. They were not regrouped into panels.
