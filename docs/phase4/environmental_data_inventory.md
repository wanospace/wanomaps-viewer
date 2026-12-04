# WanoMaps — environmental data inventory (Phase 04)

**Live check:** 5 December 2026, from a PC on a home connection.
- Tool: `test/integration/connectors_live_test.dart` with `WANOMAPS_LIVE=1`.
- Area: Kalimantan. Window: 24 h.
- All 11 connectors answered with real data. This is a PC network check, not a phone check.

## 1. Integrated and working

| Dataset | Kind | Provider | Auth | Coverage | Time | Update | Resolution | Format | Licence | Rate limit | Offline | Live result 5 Dec |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Active fire detections | observation | NASA FIRMS (VIIRS S-NPP, NOAA-20, NOAA-21, MODIS) | none (public SE Asia CSV) | SE Asia file, filtered to the area | rolling 24 h / 48 h / 7 days | ~3 h after overpass | 375 m (VIIRS), 1 km (MODIS) | CSV | NASA open data, attribution | not documented for the public files; the app keeps a copy 20 min | last download is kept and shown with its time | ok, 320 detections, 6.5 s |
| Rain now | observation | NASA GPM IMERG Early via GIBS | none | 60° N–60° S | newest half hour | 30 min, published 4–6 h later | 0.1° | PNG tiles | NASA open data | none documented | MapLibre tile cache | ok, picture of 10:30 UTC 4 Dec |
| Monthly rainfall | observation (satellite + stations) | CHIRPS v3, CHPclim v2 (UCSB) | none | land 60° N–60° S | monthly, 1981–last finished month | ~3rd week of the next month | 0.05° (~5.5 km) | Cloud-optimised GeoTIFF (byte ranges) | free with citation | none documented | downloaded ranges cached on the phone | ok, October 2026 (November not yet published), 3.5 s |
| Land cover 10 m | historical | Impact Observatory / Microsoft / Esri | none | global land | yearly 2017–2025 | yearly | 10 m | image tiles | CC BY 4.0 | Esri terms | tile cache only | ok, 2025 |
| Aquifer productivity, lithology | reference | Badan Geologi via BIG Satu Peta | none | Indonesia | static | irregular | 1:250k | ArcGIS export images | government open data | none documented | tile cache | ok |
| PIPPIB 2026-II | reference (policy) | Kementerian Kehutanan | none | Indonesia | period II 2026 | twice a year | 1:250k | ArcGIS export | government open data | — | tile cache | ok |
| PBPH concessions | reference | KLHK SIGAP (GeoServer) | none | Indonesia | Sept 2024 | irregular | 1:50k | WMS | government open data | — | tile cache | ok |
| Mining permits (WIUP) | reference | ESDM via BIG | none | Indonesia | current | irregular | — | ArcGIS export | government open data | — | tile cache | ok |
| Oil palm permits, HGU + oil palm cover | reference | BIG Satu Peta | none | Indonesia | — | — | — | ArcGIS export | — | — | — | ok, **paused in the app** by the owner's decision |
| Weather forecast | forecast | Open-Meteo (ECMWF, ICON, GFS, …) | none | global | now + 3 days | several runs a day | 2–25 km model grid | JSON | CC BY 4.0, free for non-commercial use | 10,000 calls a day (free tier) | last answer kept 30 min, shown with its time | not in the live test (unit-tested with recorded answers) |
| Hillshade, elevation | reference | Terrain Tiles on AWS (SRTM and others) | none | global | static | none | ~30 m in Kalimantan | Terrarium PNG | open, attribution | — | tiles cached as files (`dem-*.png`) | used by the elevation profile |
| Topographic map | reference | OpenTopoMap | none | global | current OSM | irregular | to z17 | tiles | ODbL / CC-BY-SA | light use only | tile cache | basemap |
| Satellite photo 2023 | historical | EOX Sentinel-2 cloudless | none | global | 2023 | yearly | 10 m | tiles | CC BY-NC-SA 4.0 | — | tile cache | basemap |

## 2. Audited, not integrated

| Dataset | Finding | Decision |
|---|---|---|
| GPM IMERG daily and monthly totals | Totals need NASA Earthdata login (GES DISC). GIBS shows only pictures, not values. | Not in Phase 04. CHIRPS covers monthly totals without a login. |
| BMKG | Public pages and a city-level forecast XML exist. No documented open API for gridded rain or a stable licence for app use. | Not integrated. |
| Sentinel-2 bands (NDVI) | Needs a keyed service (Copernicus Data Space, Sentinel Hub) or reading full scenes (hundreds of MB). An API key in the app would break the "no keys in client code" rule. | Not in Phase 04; see `vegetation_landcover_intelligence.md`. |
| Flood hazard (BNPB InaRISK) | InaRISK publishes hazard maps as web map services. Licence and stability for app use are not confirmed, and it is a modelled hazard index. | Audited only; see `flood_water_intelligence.md`. |
| Hydrography (rivers) | OSM rivers are in the basemaps. No separate river layer with values. | Rivers stay a basemap feature. |
| Slope, aspect | Can be derived from the same Terrarium DEM. | Implemented for areas (elevation range and mean slope), see `terrain_intelligence.md`. |

## 3. Rules kept

- **Observation, forecast, modelled and historical data keep their data-kind tag and colour everywhere:** catalogue, details, area report.
- **Every result shows its time:** FIRMS when it was downloaded, IMERG the half hour of the picture, CHIRPS the month, the weather forecast its run time, DEM "static".
- **A source that did not answer is shown as "no data" with a reason, never as zero.**
