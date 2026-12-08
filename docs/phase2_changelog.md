# Phase 2 changelog — Core GIS features
> Older development log (v0.3–0.15, the first "Phase 2 — core GIS" stage). The Phase 02 log that follows the 2026-12-04 audit is in [phase2/phase2_changelog.md](phase2/phase2_changelog.md).

## Flood & water layers (Map intelligence, 2026-12-08)
Three new keyless layers in the "Flood & Water" category (`lib/intel/connectors/water.dart`), each with a legend
that explains every class and what *no colour* means, opacity, an on-map pill, print legend and a tap reading:
- **Surface water history 1984–2021 (how often)** — JRC Global Surface Water v1.4 occurrence tiles
  (`storage.googleapis.com/global-surface-water/tiles2021/occurrence`, z ≤ 13, 30 m). Kind *Historical*.
  The tile ramp is red→blue with r + b = 255, so a tap gives the exact % of clear Landsat views with water.
- **Surface water months per year (2021)** — the same service's seasonality tiles; 12 exact colours = 1–12 months.
- **River flood hazard, 100-year (model)** — Copernicus EMS GloFAS WMS `FloodHazard100y` (EPSG:3857, ~90 m),
  five depth classes matched to the service's own legend colours. Kind *Modelled*; "model" in its name, pill and
  print title.
- Transparent pixels read as "nothing recorded / not modelled — does not mean safe", never as zero or dry. A GSW
  tile 404 is "no data". GSW is always read at z13 (exact colours, no downsampling blend).
- Same server check as the other tile layers (`probeGovTiles`): a dead server turns the pill red, "… · no data".
- Left out: **MERIT Hydro HAND** (no public tile service; only Google Earth Engine / file downloads),
  **BGR WHYMAP** (services.bgr.de did not answer on the day; and Indonesia already has the 1:250,000 Badan Geologi
  aquifer layers, much finer than WHYMAP's 1:25 million), **IHME** (Europe only).
- Status line: tile datasets (`DataType.tiles`) now use the raster wording in `resultLine` (was "0 detections").
- Checked on the wano35 emulator (release x86_64 build installed over the existing copy): all three draw, pills,
  legend, opacity, and tap readings (floodplain near Amuntai: hazard "Moderate (1–3 m)"; sea: 98 %, 12 months).
- Tests: `test/unit/water_layers_test.dart`; Indonesian texts in `lib/app/i18n_id.dart` (checked by
  `dataset_i18n_test.dart`).

## 0.15.3 — Code audit fixes (import safety, track recovery, FIRMS honesty)
- **Import refuses a bad uid** (`import_service.dart`): an invalid project or layer uid (`manifest.uid` issue) stops
  the import, like a version error. Before, a package with uid `../userdata` deleted the user-data folder next to
  the library (test: `import_test.dart`, re-zipped fixture).
- **Tracks never stopped get their summary back** (`TrackStore.list`): a track with no `end` but saved points is
  re-summarised from `points.csv` (app killed while recording used to show 0 m / 0 points).
- **FIRMS**: when a satellite file fails and no detections came in, the layer is "no data"
  (`kFirmsSomeMissing`), never "no detections"; with detections, the same warning is shown as a note.

## 0.15.2 — Phase 01 audit fixes (R3, R15, R16)
- **Government map failures are visible** (`probeGovTiles` in `gov_maps.dart`): before a government layer is shown,
  the app asks each tile template once for a small image (~5 km box at the area centre). No image (HTTP error,
  JSON/XML error with HTTP 200, timeout, no network) → `FetchStatus.error` with a reason; the tiles stay on the map
  in case the server recovers, and the pill on the map turns red, "… · no data". A server that answered is not
  asked again for 10 minutes unless refreshed. On the day of the check SIGAP (PBPH) answered HTTP 500 ("Cannot get a
  connection, pool error") — exactly the case that used to look like an empty map.
- **One User-Agent** with the real version (`lib/app/app_info.dart`: `kAppName`, `kAppVersion`, `kUserAgent`);
  Nominatim/Valhalla said 0.11 before. A test keeps `kAppVersion` equal to the pubspec version.
- Analyzer: small infos fixed (null-aware elements, braces, imports, `Database.close`); the remaining 30 are the
  `material.dart` → `material_ui` deprecation (a library migration, left for a separate change).
- CI pins Flutter 3.50.1.

## 0.15.1 — Oil palm permits and HGU paused
- **Paused** (owner's decision, 2026-12-04): `plantation-permits` (oil palm permits cover only some regencies)
  and `hgu-palm` (PITTI HGU / oil palm cover, to be discussed). Both stay in `allGovLayers`; `kPausedGovLayers`
  keeps them out of `govLayers` and `govLayer()`, so the catalogue, saved options and print do not offer them.
- Native Google sign-in enabled in the release build (`GOOGLE_WEB_CLIENT_ID` in the git-ignored build config).

## 0.15.0 — HGU & oil palm for all Indonesia, PIPPIB period II, layer order, fixes
- **Oil palm permits drew nothing**: one `dynamicLayers` request for the 29 regency layers was ~30,000
  characters and Satu Peta answers HTTP 400 above ~8,000. A tile layer can now come in parts (templates joined by
  newlines, `splitTileTemplates`), each its own map/print source; oil palm goes in 6 parts. Kutai Timur names the
  company `nama_perus` and Mamuju `name_obj` (a missing field blanks the whole request): per-layer label fields.
- **HGU and oil palm cover, all Indonesia** (`hgu-palm`): Satu Peta PERENCANAAN_RUANG layer 98, PITTI (Kepmenko
  Ekon 134/2022), coloured by `ktgr_ktdsn`; no company names (not published). From zoom 7.
- **PIPPIB 2026 period II** from the Ditjen Planologi geoportal (`Peta_Interaktif_2026/PIPPIB_AR_250K`, Kepmen
  9336/2026) — the SIGAP GeoServer period II layers return empty images in every CRS/style. Identify answers with
  field aliases.
- **Draw below my maps** (`<id>.below`): data layers can sit under project layers and imported files, above PDF
  maps, at the `anchor-below-maps` style layer; also in print.
- **Fixes**: FIRMS could not be switched on while signed out (a leftover guard ignored `kMemberLimits`); printed
  legend lists map images generically, not by file name; What's new shows only the latest version.
- **Google sign-in**: native Android account sheet when `GOOGLE_WEB_CLIENT_ID` is in the build config
  (`google_sign_in` → `signInWithIdToken`); browser flow otherwise.

## 0.14.0 — Company names on permit maps, track elevation, clean map view, About & changelog, animated opening
- **Company-name labels** on PBPH (SLD TextSymbolizer, `namobj`), mining permits (ArcGIS `dynamicLayers`
  `labelingInfo`, `nmoprt`) and oil palm permits (`nama_prsh`). On by default; a switch in the layer details turns
  them off (`<id>.labels` option). Printed with the map. ArcGIS labels can be cut at tile edges; GeoServer drops
  labels that would be cut.
- **Government tiles at 512 px** (`kGovTileSize`, `rasterTileSize`): a quarter of the requests to slow servers.
- **PIPPIB** now `pippib_2026_i_250k_rev` (Kepmen Kehutanan No. 2438 Tahun 2026) from zoom 5: the 2026-II service
  draws almost nothing. **Flood-prone areas removed** (service unreliable).
- **Track elevation** (`lib/geo/elevation.dart`, `lib/gps/elevation_sheet.dart`): ground profile from Terrarium /
  SRTM tiles (z12, disk cache, bilinear), lowest/highest/climb/descent with a 3 m dead band; GPS altitude as a
  second line (5 m dead band) with its ellipsoid caveat. Live GPS elevation/climb/descent while recording.
- **Clean map**: one button hides every control (and the navigation bar); a small button brings them back.
- **Settings regrouped** (General / Map / Phone / About); "Advanced" renamed "Own basemap server". **About** shows
  the logo, tagline, what the app does and a per-version changelog (`lib/app/whats_new.dart`).
- **Animated opening** (`SplashOverlay` in `lib/app/brand.dart`), native Flutter: gate and dome assemble, gold line,
  "WanoMaps" and the tagline "Map the field. Read the land.".
- **Print**: small WanoMaps watermark in the map frame; grid labels on every line in full D°MM'SS" with DMS
  intervals.
- **Accounts**: sign-in (Google, email) enabled and optional; member limits switched off (`kMemberLimits`).

## 0.13.0 — Government thematic maps, map-first start with the logo, grouped catalogue, full Indonesian catalogue
- **Government thematic maps** (`lib/intel/connectors/gov_maps.dart`): aquifer productivity and aquifer lithology
  (Badan Geologi via BIG Satu Peta ArcGIS REST), flood-prone areas 1:50,000 (BIG, shown as *Modelled*), PIPPIB
  2026 period II and PBPH forest concessions HTI/HPH (KLHK SIGAP WMS, styled with SLD), mining permit areas WIUP
  (ESDM via Satu Peta, outlines only) and oil palm location/business permits (regencies via Satu Peta, partial
  coverage stated). Tap reads the record (ArcGIS identify / WMS GetFeatureInfo) with labelled fields; each layer
  states its edition, scale and limits ("no colour" is never presented as "no permit" or "safe"). Legend in the
  details sheet, a pill on the map, legend and title on the printed sheet. SIGAP layers draw from zoom 8.
- **Map-first start**: the app opens on the map behind a short loading screen with the WanoMaps mark (drawn from
  vector geometry in `lib/app/brand.dart`); new launcher icon, adaptive icon and Android 12+ splash generated by
  `tool/make_brand_assets.py`.
- **Catalogue grouped by category** in folding sections with counts; sections with layers on the map, and all
  sections while searching or filtering, open by default. New categories *Geology & Groundwater* and
  *Permits & Forest Policy*.
- **Indonesian catalogue**: every dataset name, description, provider, licence, coverage, period, update
  frequency and limitation, plus legends and attribute labels (`lib/app/i18n_id_data.dart`); a unit test fails
  when any catalogue text lacks an Indonesian entry. Status lines, filters and tags translated too.

## 0.12.0 — Data layers read at a point, legends on the map, tidier print sheet
- **"Data layers at this point"** (`lib/intel/point_data_sheet.dart`, `lib/intel/point_reading.dart`): a tap on the
  map reads every switched-on raster layer — monthly rainfall (CHIRPS mm and % of normal), land cover class with what
  it means on the ground, and rain now (IMERG mm/h range). When a project (WMP) or imported feature is under the
  finger, the readings are shown at the top of its attribute sheet, so the feature no longer hides the data layer.
  Land cover and rain are read from the same map tile the app draws, matched exactly to the provider's colour table
  (Esri cartographic renderer; GIBS `GPM_Precipitation_Rate` v1.3, 220 ranges). GIBS "below 0.1 mm/h" and "no data"
  are told apart; an unknown colour is reported as unknown, never guessed.
- **Status pills for monthly rainfall and land cover** next to the rain pill: tap to open legend, month/year and
  opacity. Pills keep clear of the button column. CHIRPS legend now lists each colour as a range (0–50 mm …);
  land cover legend explains every class (e.g. tree plantations are "Trees").
- **Print sheet redesigned**: map frame plus one panel (right in landscape, below in portrait) with
  "WANOMAPS", the map title, issue date, north arrow and scale bar, legend (class colours as ranges, two columns
  when long), a map information table and credits — no empty boxes. Default title from the layers shown
  ("Peta Firespot", "Peta Curah Hujan Bulanan dan Tutupan Lahan"; project/imported data/marks otherwise), file
  name "WanoMaps - <title> <date>.pdf". The MapLibre logo the snapshotter draws in the corner is cut off (a strip
  is rendered above and below the frame and removed, so the extent and georeference stay exact).

## 0.11.0 — Monthly rainfall (CHIRPS), print to georeferenced PDF, compass heading-up, membership switched off for testing
- **Print map (PDF)** (`lib/print/`, printer button on the map): the area on screen as an A4 or A3 sheet, landscape
  or portrait, laid out like a classic GIS print template (title and subtitle on top; map frame with a degree grid;
  north arrow, legend and a "Map information" box; scale bar, print note and credits at the bottom). Content is
  generic and filled in automatically: centre, extent, scale (1:n, true along the centre line), coordinate system,
  date and time of issue, app version, legend of what is actually on the map (basemap, imported layers, markers /
  lines / areas, GPS tracks, fire detections with "not confirmed fires", rain, CHIRPS month, land cover year), and
  credits of the layers drawn. The PDF carries an ISO 32000 geospatial viewport (EPSG:3857), so QGIS/GDAL, Avenza
  and Acrobat place it; checked with GDAL against the phone's on-screen centre coordinate (exact). How it works:
  MapLibre's snapshotter draws only the style document, so the app writes the current state into a copy of the style
  (user data inline, overlays as sources, runtime icons as dots), swaps it in for the snapshot and swaps the normal
  style back (the camera, layers and switches are restored). The map is printed north-up.
- **429 / 5xx from data providers** are shown as "provider busy / temporary problem, try later" (and the offline copy
  is used when there is one) instead of "no month published".
- **Name**: the app is called "WanoMaps" everywhere (no "Viewer").
- **Rainfall per month (CHIRPS v3)** (`lib/intel/connectors/chirps.dart`, `lib/intel/tiff_lite.dart`): monthly rain
  from the Climate Hazards Center (UCSB), satellite + rain gauges, 0.05° (~5.5 km), land only. Two views: total mm,
  or percent of the long-term mean (CHPclim v2) — drier/wetter than usual. Month picker (newest published or the
  last 24 months). The app reads only the needed part of the global Cloud Optimized GeoTIFF by HTTP range requests
  (Kalimantan = one 512 px tile, a few hundred KB; the long-term mean ~2 MB per calendar month, first time only),
  decodes LZW float32 on the phone and colours it; sea and lakes stay transparent (no data, not zero). Tap the map
  to read mm, the normal and percent of normal at a point. "Whole region" reads Indonesia.
- **Compass button**: first tap north up (as before); tap again while north is up and the map turns with the phone
  (compass; GPS course when moving fast); tap once more for north up. A phone without a compass says so.
- **Membership switched off** (`kAccountsEnabled = false` in `lib/account/account.dart`) at the owner's request while
  the app is tested: no sign-in menu, no file limit, fire detections and topographic map open to everyone. The
  account code and the Supabase tables stay; set the flag to true to bring it back.

## 0.10.0 — Land cover map, rain from satellites, weather forecast
- **Land cover 10 m** (`lib/intel/connectors/landcover.dart`): yearly Sentinel-2 land use / land cover maps by
  Impact Observatory, Microsoft and Esri, 2017–2025, from Esri's public image service (no key). Classes water,
  trees, flooded vegetation, crops, built area, bare ground, rangeland; year picker and legend in the layer
  details. Data CC BY 4.0; service under Esri terms. Limitation shown: oil palm and other tree plantations are
  classed as "Trees".
- **Rain now** (`lib/intel/connectors/rain.dart`): NASA GPM IMERG 30-minute rain rate (Early run) as tiles from
  NASA GIBS. The app asks GIBS for the newest published half-hour and draws exactly that one; a map pill and the
  details show the half-hour in local time and its age (usually 4–6 h). Legend in mm/h. Labelled a satellite
  estimate, ~10 km pixels.
- **Weather forecast** (`lib/intel/connectors/weather.dart`, `weather_sheet.dart`): Map intelligence ▸ Weather
  forecast ▸ "Forecast" for the map centre: model "now", next 24 hours (chance of rain, mm) and 3 days, from
  Open-Meteo (CC BY 4.0, free API non-commercial). Position rounded to 0.01° before it is sent; missing values show
  "—", never 0; labelled a forecast, with a pointer to BMKG for official warnings.
- The Sentinel-2 entry is now "Satellite photo 2023" under a new **Satellite Imagery** category, so it is no longer
  mistaken for a land cover map.
- Raster layers are added to and removed from the live map (no map rebuild), below fire points and user drawings.
- Privacy page and credits list the new providers. Not done: BMKG official forecast (needs a village code lookup).

## 0.9.0 — Optional membership (Google or email), place name on photos, marker picture symbols
- **Membership** (`lib/account/`, Supabase Auth): Settings ▸ "Sign in or become a member". Free; Google
  or email + password, password reset, sign out, delete account. Without an account: at most 2 PDF +
  WMP files (KML/KMZ/GPX/GeoJSON and offline basemaps unlimited); fire detections and the topographic
  map are member features. Files above the limit are kept, locked, never deleted. Session in
  Keystore-backed storage; server keeps only login + a name (RLS, owner-only). Details and the owner's
  dashboard steps: `docs/accounts_plan.md`; database: `supabase/migrations/`.
- **Photo stamp**: the "GPS ±N m" text is gone from the picture (it is the phone's own estimate and
  swings with the sky view; it stays in the EXIF data). In its place: village, district, regency and
  province from OpenStreetMap Nominatim when online; without signal the line is simply left out.
  Settings ▸ Map tools ▸ "Write the place name on the photo" (sends the photo position to OSM).
- **Marker symbols**: 46 picture pins in four groups (places, nature, transport, work & safety) besides
  the 7 shapes; white sign on the marker colour (dark sign on light colours).

## 0.8.0 — Marker photos with coordinates, generic label preview, more Indonesian
- **Photos on markers** (`lib/userdata/marker_photos.dart`, `geophoto.dart`, `geophoto_core.dart`): Mark ▸ "Photo at
  my position" takes a GPS fix, opens the camera and saves the marker with the photo; any marker's details have
  a Photo button and a strip of thumbnails (full-screen viewer with zoom, Share, Delete).
  - The photo is **stamped** bottom-left like a timestamp camera: date-time with UTC offset, decimal degrees,
    DMS, UTM and the source ("GPS ±5 m", or "Marker position (no GPS fix)" — a photo is never labelled with a
    GPS fix it does not have).
  - The JPEG carries **EXIF GPS** (lat/lon as DMS rationals, WGS-84 datum, altitude when known, horizontal
    accuracy, date) and DateTimeOriginal, so gallery and GIS apps place it on a map.
  - Photos live in the project's `photos/` folder; a copy goes to the phone gallery (album WanoMaps) unless
    Settings ▸ Map tools ▸ "Also save to the phone gallery" is off. Deleting a marker deletes its photos; the
    gallery copy is left alone.
- **Label preview** in Settings shows "Village · River" instead of plantation block codes; WanoMaps stays generic.
- More screens in Indonesian (marker form, marker details, default marker names, snackbars).
- Login / premium tiers: planned only, see `docs/accounts_plan.md` (nothing changed in Supabase yet).

## 0.7.0 — Bahasa Indonesia, GPS direction arrow, smooth GPS movement; hotspot-per-block parked
- **Bahasa Indonesia** (`lib/app/i18n.dart`, `lib/app/i18n_id.dart`): Settings ▸ Language switches app menus and
  messages between English (default) and Indonesian; Material dialogs follow (flutter_localizations). The
  English text is the key, so a missing entry shows English instead of nothing; a unit test fails when a
  `tr()` text has no Indonesian entry. Project content (layer names, attributes, labels) is never translated.
- **Direction arrow** (`lib/gps/compass.dart`): a triangle in front of the GPS dot shows where the phone points
  (tilt-compensated compass from accelerometer + magnetometer, read only while GPS is on). When moving faster
  than 1.5 m/s the GPS course is used instead. Landscape is handled. No arrow when the phone has no
  magnetometer.
- **Smooth GPS movement** (`lib/gps/smooth_position.dart`): the dot, accuracy circle and the followed camera glide
  from one fix to the next over about one fix interval (~30 frames/s), instead of jumping once a second; the
  arrow turns the short way round. Only the drawing is smoothed — tracks, coordinates and distances use the
  real fixes, and the dot never runs ahead of the last real fix. While recording, a short line joins the last
  recorded point to the moving dot.
- **Hotspots near my blocks removed from WanoMaps** and parked in `parked/dinamikamaps/proximity/` for
  DinamikaMaps (`.dmp`), which will ship a plantation base dataset. WanoMaps stays generic: imported WMP/PDF
  need not have block labels or share one area.

## 0.6.0 — Settings menu, readable block labels, three ways to place a marker, UTM (hotspots near blocks moved out in 0.7.0)
- **Settings as a menu** (`lib/app/settings_screen.dart`): main page lists Appearance, Map tools, Battery & data,
  Privacy & security, Language, Storage, Advanced, About; each opens its own page. Privacy & security shows
  the real location permission (change in Android settings) and what leaves the phone. Language: English
  only for now (Bahasa Indonesia listed as not available yet).
- **Readable WMP labels** (`lib/map/style_builder.dart`): QGIS label sizes (e.g. 5.5 pt → 7.3 px) are raised
  to at least 10 px and scaled by the new *Label size* setting (Small / Normal / Large). Import report now
  warns when QGIS labels are switched on but the package has none (packages from Builder before 0.7.0).
- **Marker sources** (`lib/userdata/mark_sources.dart`): Mark asks (or uses the default from Map tools)
  *At the crosshair*, *At my GPS position* (waits for a fresh fix, shows accuracy, stored in the notes) or
  *Enter coordinates* (decimal, DMS or UTM, live preview in all three; *Show* only flies there, *Add
  marker* saves it). Long-press Mark always asks.
- **UTM** (`lib/geo/utm.dart`): WGS 84 UTM to/from lat/long (Krüger series), typed UTM like `50N 542624 82179`
  in search and the coordinate dialog, UTM as a third centre-coordinate format, UTM row in marker details.
  Checked against the X_UTM/Y_UTM fields of the real block layer (< 0.5 m).
- **Hotspots near my blocks** (`lib/intel/proximity*.dart`): picks polygon layers with a block field
  (BLOK/AFDELING auto-detected), counts FIRMS detections inside or within 0.5 / 1 / 2 / 5 km per block,
  nearest block in the detection sheet, tap a block to fly to it, count in the fire pill. Distances use the
  pixel centre; the card says "inside" is not a confirmed fire. No report is shown until fire data has
  actually been received (never "no detection" for missing data). Blocks load in a background isolate from
  the simplified display copy (compact Float64 rings) to stay within phone memory.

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
