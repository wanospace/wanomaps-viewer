# WanoMaps — UI/UX current state (before Phase 04)

Screens were checked on the Android emulator (1080 × 2400, light theme), release 0.17.0.

## Overall

**What works:**
- The theme is already calm: neutral surfaces, one accent, thin borders, no gradients.
- The map opens first.
- Data kinds have their own colours.

**What does not work:**
- There are no shared components, so the same idea looks different on different screens:
  - Section headers: teal capitals in the catalogue, teal title case in the Library, grey capitals in Settings.
  - Status tags: `KindTag` in intelligence, Material `Chip` in the Library, `StatusPill` on the map.
  - Empty states: each screen draws its own, and several screens have none.
- The type sizes are ad hoc: 10, 10.5, 11, 11.5, 12, 12.5 and 13 px all occur.
- Spacing is ad hoc: 2, 4, 6, 8, 10, 12, 14 and 16 px.

## Screen by screen

| Screen | Problems | Severity |
|---|---|---|
| **Map workspace** | 10 round buttons in one column; zoom, print and "zoom to data" are always on screen although they are rarely needed. Each pill has a shadow. The search bar is a 24 px "pill" with a shadow. The toolbar card sits over a separate navigation bar, so there are two bars stacked at the bottom. | high |
| **Map intelligence** | One long list in 9 categories. The categories have no icon or colour, so they are hard to scan. The filter chip labels are invisible (defect). There are no statistics or charts: the user sees layers, not answers. The area and the time window are two separate controls at the top, before any data. | high |
| **Dataset details** | Good content: provider, licence, resolution, period, limitations. The layout is a plain list of rows, and the metadata block looks the same as the controls. | medium |
| **Layer panel** | Works and is complete: groups, legend, opacity, order. Dense `ListTile`s, no section structure; "Created in WanoMaps" and the imported files read as one list. | medium |
| **Library** | Cards with thumbnails are fine. No search, no sort, no shortcuts. The "Open file" button covers the last row. No way to reach Map intelligence or the last map from here. | medium |
| **Settings** | Already grouped (General, Map, Phone). The section labels and cards differ from the other screens. | low |
| **Field tools** (mark, measure, draw, track, route) | The toolbar is clear. The tool panel is functional. | low |
| **Print sheet** | Plain list of options; works. | low |
| **States** | Loading is a mix of spinners and pills, offline is a red pill, errors are sometimes a snackbar and sometimes a line. There is no common empty, loading or error component. | medium |

## Accessibility

- Touch targets: map buttons 44 px, toolbar items about 48 px high. These are fine for field use and are kept at 44 px or more.
- Contrast: muted text `#6B7280` on white is 4.8:1, which passes AA. The dark-theme muted text `#9CA3AF` on `#16181B` is 7.4:1.
- The filter-chip defect also removes the accessible label of those chips.
