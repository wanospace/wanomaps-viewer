# WanoMaps — architecture and risk assessment (Phase 04)

## Current layering

| Layer | Where | Phase 04 change |
|---|---|---|
| UI components and screens | `app/`, `map/*_sheet.dart`, `intel/*_sheets.dart`, `projects/` | new shared `app/ui.dart`; screens use it |
| Domain and GIS processing | `geo/` (geodesy, spatial, UTM, elevation) | reused; no change to existing functions |
| Analytics | **new** `intel/analysis.dart` (pure Dart, no Flutter imports) | fire counts, area report statistics |
| Data providers | `intel/connectors/*` | unchanged |
| Caching | `intel/http_cache.dart` (HTTP bodies and byte ranges), DEM tile files, MapLibre tile cache | unchanged; the area report reads what the controller already holds |
| State | `intel/intel_controller.dart` (Riverpod) | unchanged |
| Map rendering | `map/map_screen.dart`, `map/style_builder.dart` | controls regrouped; rendering unchanged |

**No architecture change is needed.** Analytics live in a new pure-Dart file, so they are testable without widgets. This follows the brief's "no calculations inside widgets".

## Performance

- **Area report:** point-in-polygon for up to a few thousand FIRMS points, plus a CHIRPS cell scan limited to the polygon's bounding box. Measured on the PC: 11 ms for a plantation block. For the 597,021-vertex permit it was 1.6 s, after packing the rings into typed arrays (7.4 s before). Both run through `compute`.
- **DEM:** at most 36 samples on a grid inside the polygon, three heights each (for the slope). The tiles are cached as files, so a second report works offline.
- **Map controls:** fewer widgets on screen than before.

## Risks

| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| Theme change makes a screen unreadable in one mode | medium | medium | screenshots of light and dark mode on every screen |
| `map_screen.dart` (2,300 lines) regression while regrouping controls | medium | high | only the control column and the pill styling change; the full test suite and emulator checks follow |
| Users miss a moved button | low | medium | the More menu keeps the same names; documented in What's new |
| A data source changes format | low | medium | existing connector tests; the report shows "no data" with a reason |
| Statistics misread as official assessments | medium | high | the report says "detections, not confirmed fires", tags each value with its data kind, and gives the method in one line |

## Shortcuts taken (marked in code with `shortcut:`)

- **DEM samples:** a regular grid of at most 64 points, not every DEM cell. Enough for a range and a mean in a block. A whole-permit histogram would need tile-level processing.
- **CHIRPS cells:** a cell counts when its centre is inside the polygon. A block smaller than one cell (5.5 km) gets the value at its centre point, and the report says so.
