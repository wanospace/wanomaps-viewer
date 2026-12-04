# WanoMaps — recommendations for Phase 03 and Phase 04

Written at the end of Phase 02, 4 December 2026. The items are in order of value for the field team. Each one names the data it would use; nothing here needs a new paid service unless marked.

## 1. Before anything else (owner tasks, no code)

1. **Phone checks:** run the six checks in `field_tools_status.md`. Every "requires physical device verification" row in Phase 02 waits on them.
2. **Supabase:**
   - allow-list the redirect URL `com.wanospace.wanomaps://login-callback`;
   - turn on leaked-password protection.
3. **Release keystore** for Play Store signing. It stays with the owner and is never committed.
4. **Google sign-in:** to bring it back, set up the Android OAuth client, then set `kGoogleSignInEnabled = true`.

## 2. Phase 03: small, reliable improvements

| # | Item | Why | Size |
|---|---|---|---|
| 1 | Probe land-cover tiles before showing them, reusing `probeGovTiles` | Today an Esri outage gives an empty layer with no warning (`map_intelligence_status.md`) | Small |
| 2 | Open-Meteo licence | The free tier is non-commercial. Either buy a plan or switch the weather source before company use. | Decision + small |
| 3 | Privacy text still mentions Google sign-in | Hidden feature still described | Very small |
| 4 | Stopped-track recovery: show the user when a track was recovered | Today it is silent | Small |
| 5 | Remove `lib/app/not_implemented_screen.dart` if still unused | Dead code | Very small |

## 3. Plantation intelligence (Phase 03)

Only what current sources support reliably:

| Priority | Capability | Data | Limits to state in the app |
|---|---|---|---|
| 1 | Rainfall at a point or block: 3, 6 and 12-month totals and comparison with normal | CHIRPS v3, already in the app | One pixel is about 5.5 km. It shows the regional trend, not one block. |
| 2 | Land-cover change between two years at a point | Esri / Impact Observatory 10 m, 2017–2025, already in the app | Plantations show as "trees"; it does not tell oil palm from forest. |
| 3 | Slope along a track or at a point | DEM already used for elevation | About 30 m and measured at the top of the canopy, so it is rough |
| — | Fire hotspots near a block | FIRMS | These are detections, not confirmed fires. Alerts are parked for DinamikaMaps. |
| Do not build | Flood risk | No stable official source (the old one was removed in 0.14) | — |
| Do not build yet | NDVI / vegetation health | Needs a keyed or paid service, or a proxy server | — |
| Keep as is | Peat | PIPPIB peat category (1:250,000) | Indicative only, not an official peat map |

The oil palm permit and HGU layers stay paused (`kPausedGovLayers`) until the owner decides. Their servers answered in the T9 live check.

## 4. Phase 04: UI/UX recommendations

From working through the app in Phase 02. They fit the UI/UX brief: keep the map visible first.

1. **Layer manager with ordering.** Replace the single "Draw below my maps" switch with one list:
   - basemap, project, imported data, Map Intelligence;
   - drag to reorder, with opacity per layer;
   - the same order used on screen and on paper.

   This touches `style_builder`, the layer panel and print, so it needs its own design pass.
2. **One status language for data layers:**
   - a pill with a colour for ok, old copy, no data and loading;
   - the pill opens the reason and the source.

   The red "no data" pill from T2 is the first part of this.
3. **Bottom-sheet stack.** Tools, layer details, point readings and photos all open sheets. Use one consistent sheet height and one back behaviour so the map is never fully covered.
4. **Field mode:**
   - large buttons for record track, add marker and take photo;
   - high-contrast map controls for sunlight;
   - fewer taps with gloves.
5. **Print preview.** Show the page frame on the map before printing, so the user sees what fits on A4 or A3.
6. **Design system:**
   - tokens for colour, type and spacing in `app/theme.dart`;
   - shared components for pills, legend rows and sheet headers, so later screens stay consistent.
7. **Language:** keep English keys with Indonesian translations, and test every new string with `i18n_test.dart`.

## 5. Out of scope for Phase 03 (as in the Phase 02 brief)

Multi-client, DinamikaMaps, WebGIS, multi-tenant, AI, major backend migration.
