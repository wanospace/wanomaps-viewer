# WanoMaps — design system (Phase 04)

Name: **Field Precision**. It evolves the Phase 02 "Precision & Technical" theme rather than replacing it: same neutral surfaces and one teal accent (shared with WanoMaps Builder). What is new is a fixed scale for colour roles, type and spacing, plus one set of shared components.

Code: `lib/app/theme.dart` (tokens, `ThemeData`) and `lib/app/ui.dart` (components).

## 1. References and what is taken from each

| Reference | Principle adopted | Where in WanoMaps |
|---|---|---|
| Linear | Restrained colour: one accent, grey hierarchy. Hairline borders instead of shadows. Small uppercase section labels. A tight type scale. | All screens: `SectionLabel`, `Panel`, 1 px borders, no card shadows |
| Mapbox Studio | The map is the canvas. Controls are grouped by job. Layer rows are compact, with swatch, name and actions. | Grouped map controls, layer panel rows |
| ArcGIS Field Maps | Identify first: feature sheet with measures, then related information. Large touch targets for gloves and sun. | Feature sheet "Environment" section, 44 px minimum targets |
| Apple Maps | Floating controls, contextual bottom sheets, rarely used actions behind one "more" button. | Map "More" menu, sheets with a common `SheetHeader` |

Not taken:
- glassmorphism
- gradients
- large hero headings
- dashboards made of many cards

## 2. Colour tokens (`WanoColors`)

| Token | Light | Dark | Use |
|---|---|---|---|
| `bg` | `#F7F8F9` | `#0F1113` | scaffold |
| `bg2` | `#F0F2F4` | `#15181B` | grouped backgrounds, input fill |
| `surface` | `#FFFFFF` | `#181B1F` | sheets, panels, map controls |
| `elevated` | `#FFFFFF` | `#1F2328` | menus, dialogs |
| `text` | `#14171A` | `#E7E9EC` | primary text |
| `text2` | `#40464E` | `#B5BBC3` | secondary text |
| `muted` | `#6B7280` | `#8B929C` | captions, metadata labels |
| `border` | `#E2E5E9` | `#2A2F35` | hairlines, dividers |
| `accent` | `#0F766E` | `#4FC2B4` | primary actions, selection |
| `success` | `#2F9E44` | `#5FCF75` | ok status, GPS good |
| `warning` | `#D9480F` (text) / `#F08C00` (fill) | `#FFA94D` | stale data, GPS fair |
| `danger` | `#C92A2A` | `#FF6B6B` | errors, no data |
| `info` | `#1C7ED6` | `#4DABF7` | neutral notices |

**Analytic colours** keep one meaning each and are never used for decoration:

| Token | Meaning |
|---|---|
| `fire` | heat detections |
| `water` | rain, flood, rivers |
| `vegetation` | land cover, vegetation |
| `caution` | warning conditions |
| `terrain` | elevation, slope |
| `neutral` | reference layers, permits |

The Phase 02 **data-kind colours** stay (observation, forecast, modelled, historical, reference). They tag what kind of evidence a value is.

## 3. Typography

The system font is kept: Roboto on Android. It is the font the phone already has, so the APK does not grow and nothing has to be downloaded. The hierarchy comes from size and weight, not from a new font.

| Role | Size / weight | Notes |
|---|---|---|
| Display | 28 / 600, −0.4 tracking | rarely used (empty states) |
| Page title | 20 / 600, −0.2 | app bar titles, sheet titles |
| Section title | 15 / 600 | panels |
| Section label | 11 / 600, +0.8 tracking, uppercase, `muted` | groups in lists |
| Body | 14 / 400, height 1.4 | |
| Secondary | 13 / 400, `text2` | |
| Caption | 11.5 / 400, `muted` | metadata, provenance |
| Numeric | 15–22 / 600, tabular figures | statistics, coordinates |

## 4. Spacing, radius, elevation

- **Spacing scale (`Space`):** 4, 8, 12, 16, 24, 32. No other values in new code.
- **Radius:** 6 px for small items (chips, tags, inputs), 10 px for panels and map controls, 16 px for the top of bottom sheets.
- **Elevation:** map controls get one soft shadow, because they float over imagery. Everything else is flat with a 1 px border.

## 5. Components (`lib/app/ui.dart`)

| Component | Replaces |
|---|---|
| `SectionLabel` | three different header styles (catalogue, Library, Settings) |
| `Panel` | ad-hoc `Card`s with different paddings |
| `SheetHeader` | title + subtitle + action, written per sheet |
| `MapControlGroup` / `MapControl` | ten separate `MapRoundButton`s |
| `StatusPill` (restyled, in `map_hud.dart`) | pills with shadows |
| `Tag` (from `KindTag`) | `KindTag`, `Chip` used as tags |
| `MetaRow` | label/value rows in details and reports |
| `StatValue` | statistics with unit and caption |
| `StateMessage` (empty / loading / offline / error) | per-screen empty texts, bare spinners |
| `MiniBarChart` | none (new: daily fire counts) |

Buttons, inputs, chips, segmented buttons, switches, sliders, dialogs and the navigation bar are styled once in `ThemeData`, not per screen.
