# Phase 2 changelog — Core GIS features

## 0.5.0 — Intelligence Stage 1 (foundation) + first dataset: fire detections
- **Design system** (`lib/app/theme.dart`): neutral white/grey and deep-charcoal surfaces (not pure black),
  one teal accent, thin borders instead of shadows, smaller radii; semantic data colours
  (`DataColors`: observation / forecast / modelled / historical) tuned for both themes. Map buttons and
  panels use the same tokens.
- **Intelligence foundation** (`lib/intel/`): `DatasetDef` metadata (provider, licence, type, coverage,
  resolution, period, update frequency, limitations, kind), `Connector` interface with cancellation,
  `LayerResult` with distinct *loading / ok / empty / no-data* states, shared time window
  (24 h / 48 h / 7 d) and area of interest (Kalimantan, Southeast Asia), disk cache (`HttpCache`: fresh copy
  reused, stale copy shown with its real age when offline, 40 MB cap, clear in Settings).
- **Catalogue** (satellite button on the map): search, filters (All / On map / Favourites), favourites,
  categories, activation, details sheet with all metadata, opacity, legend, refresh, provider link. Lists
  only datasets that really work.
- **Active fire detections — NASA FIRMS** (VIIRS NOAA-20, NOAA-21, S-NPP; MODIS Terra/Aqua) from the public
  regional files: no API key, no server. Points coloured by age (< 6 h, 6–24 h, 24–48 h, older), faint when
  low confidence, density glow at regional zoom; tap → satellite, overpass in WIB and UTC, confidence
  (provider value kept), FRP, brightness, pixel size (spatial uncertainty), day/night, exact coordinates;
  always labelled "Observation — not a confirmed fire". Status pill on the map ("Fires · 293 · 24 h",
  "no data" when nothing could be loaded).
- Verified on the emulator on 2026-12-03: 293 detections in Kalimantan (24 h); a tapped NOAA-21 point
  matches the NASA file exactly (-1.89492, 115.86218, 300.35 K, 2.03 MW). Offline without a cached copy →
  "no data"; offline with a copy → data shown with its download time. Found and fixed during this check:
  map-tap geometry is quantised to the tile grid (~35 m off at zoom 6), so exact coordinates are now kept
  in the feature properties.

## 0.4.0 — feedback from the first field test on a phone
- **GeoPDF upside down (north ↔ south) fixed.** Some PDF writers measure the frame's control points
  (LPTS) from the top. The reader now follows the BBox orientation as written and, as a safety net,
  never accepts a mirrored georeference (a real map is never mirrored): it flips the frame north-up
  and notes it in the import report. GeoPDFs already imported with 0.3.0 are repaired automatically
  when drawn — no re-import needed. Tests: `test/unit/geopdf_test.dart`.
- **Settings simplified.** The ArcGIS key field and the key-based "Satellite HD (Esri)" basemap are
  gone. The basemap list only shows sources that work without any account. The own tile server moved
  under "Advanced" and is listed only once a valid URL is set. New: theme Auto/Light/Dark.
- **Tracking tab removed.** The Track button on the map opens tracking as a sheet over the map
  (GPS status, record/pause/stop, live stats, saved tracks, export). The red REC badge opens it too.
  Navigation is now Maps · Library · Settings.
- **Lighter by choice.** Each map tool (Mark, Measure, Draw, Track, Route) can be hidden. "Online
  services" turns place search, routing and the connection check off completely. **Battery saver**
  makes the "My location" GPS update every 3 s / 3 m (recording keeps full detail). The viewing GPS now
  pauses while the app is in the background (it used to keep running at 1 Hz).
- Stage 0 audit for the Environmental & Plantation Intelligence direction:
  `docs/intelligence_stage0_audit.md`.


Version 0.3.0. Builds on 0.2.0; nothing from 0.2.0 was removed (WMP import, labels, overlays, GeoPDF,
PDF reader, satellite basemaps, settings all kept and re-checked).

## Milestone A — Map foundation
- Basemap selector grouped **Online / Offline**, each entry with its provider attribution:
  Street map (OSM), Satellite (Sentinel-2), Satellite HD (Esri, own key), **Terrain** (hillshade computed
  on the phone from AWS Terrain Tiles), **Topographic** (OpenTopoMap), Custom XYZ, **offline raster
  MBTiles** (opened from Library, copied to app storage, removable), None.
- Own **compass** (needle follows the bearing, tap = north-up and flat), **scale bar** (1-2-5 steps,
  correct for latitude and MapLibre's 512 px tiles), live **centre coordinates** (DD ↔ DMS on tap,
  long-press copies), zoom buttons, zoom-to-data.
- Status badges: **Loading map…** (camera move → map idle), **Offline · cached tiles only** (HTTP HEAD to
  the active basemap's tile host every 30 s, offline after 2 failures in a row; MapLibre gives Flutter no per-tile errors), **Offline
  basemap**, GPS state, recording.
- Attribution line above the toolbar (tap → all credits). MapLibre's own attribution button is off.

## Milestone B — Crosshair & markers
- Fixed centre **crosshair**; the coordinate shown is the point under it.
- **Mark** = "Add Marker at Center": name, category (General location, Survey point, Building,
  Observation, Hotspot, Custom), symbol (pin, circle, square, triangle, diamond, star, flag), colour,
  description, notes; created/modified timestamps.
- Tap a marker → details: coordinates (copy), distance and bearing from the GPS position, edit, move to
  crosshair (with undo), navigate (hands the point to the phone's navigation app via `geo:`), export,
  delete (confirmed).
- Storage: `documents/wanomaps/userdata/projects/<project uid>/annotations.json` — never inside the WMP;
  re-opening (or re-importing) the project brings its markers back. Atomic writes; a damaged file is
  kept as `.damaged-*` instead of being overwritten.

## Milestone C — Layers & identify
- Layer panel keeps groups, visibility, geometry type and legend; new section "Created in WanoMaps"
  (markers & drawings, each saved track) with switches.
- Identify highlights the tapped feature in yellow using the **full-precision geometry from the
  GeoPackage** (the drawn copy may be simplified); tap tolerance ±14 px.

## Milestone D — Measure & draw
- **Measure distance** (total + every segment labelled on the map) and **Measure area** (m², ha, km² and
  perimeter). Geodesic on WGS84 (Vincenty for lengths, authalic-sphere excess for areas).
- **Draw point / line / polygon** with colour, width, fill opacity, name, description, notes.
- Vertices: tap the map or "Add point" at the crosshair; tap a vertex to select, then **Move here** /
  **Delete point**; a new point is inserted after the selected one; undo, clear, finish.
- Measurements can be saved; saved drawings/measurements can be re-opened for **Edit shape**.

## Milestone E — GPS & tracking
- Real GPS only (`geolocator`, fused provider). Permission flow, service-off and blocked-permission
  states with a Settings shortcut; accuracy circle; heading arrow only while moving (> 0.7 m/s);
  follow mode (stops when you pan).
- **Tracking** tab: start, pause/resume (new segment), stop & save; live distance, elapsed, moving
  time, average/max speed, points and skipped poor fixes (> ±40 m). Points are appended to
  `points.csv` as they arrive, so a crash loses nothing.
- Recording runs as an Android **foreground service** with a notification (keeps going with the screen
  locked). Permissions: location, foreground-service-location, notifications, wake lock.
- History: show on map, rename, export, delete (confirmed). Red REC badge on the map.

## Milestone F — PDF
- Unchanged from 0.2.0 and re-checked: plain PDF reader, GeoPDF placed on the map.

## Milestone G — Search & routing
- One search box: coordinates (decimal or DMS), my markers/drawings, project layers, project feature
  attributes (GeoPackage, offline) and — only when the user presses Search — places/addresses online
  via **Nominatim** (1 request/s, app User-Agent, no autocomplete, per the OSMF policy).
- **Route** (online only, labelled): walking or driving from the GPS position (or a start set at the
  crosshair) to the crosshair; distance, ETA, turn-by-turn list; Valhalla on the FOSSGIS server.

## Milestone H — Offline & export
- Export markers/drawings/measurements and tracks to **GPX, KML, KMZ, GeoJSON** through Android's
  "Save to" dialog. Per item (marker details, track menu) or all at once (Tracking tab).
- Offline: project data, user data, offline MBTiles basemaps and the None basemap need no network;
  online basemaps show tiles already viewed from MapLibre's ambient cache.

## Known limitations (0.3.0)
- GPS, background tracking and routing were checked on the Android emulator only (simulated fixes via
  `adb emu geo fix`); behaviour on a real phone in the field still has to be confirmed.
- Routing and place search need internet; the FOSSGIS Valhalla server is a public demo with fair-use limits.
- No offline routing; no vector offline basemap (raster MBTiles only).
- Offline MBTiles basemap import, Navigate hand-off and KML/KMZ/GeoJSON exports were not checked by hand.
- "Loading map…" is a hint only (MapLibre does not report tile progress); it clears after map idle or 8 s.
