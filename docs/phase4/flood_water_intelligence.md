# WanoMaps — flood and water intelligence (Phase 04, audit only)

**Nothing was implemented in this module in Phase 04.** This document records why.

## What exists in the app

| Item | Data |
|---|---|
| Rivers and water bodies | OpenStreetMap, in the basemaps (no values, no stream order) |
| Rain now, monthly rain | IMERG and CHIRPS (see `rainfall_weather_intelligence.md`) |
| Aquifer productivity and lithology | Badan Geologi via BIG; groundwater, not surface flooding |
| Elevation | Terrain Tiles (SRTM, about 30 m) |

## Candidates checked

| Candidate | Finding | Decision |
|---|---|---|
| BNPB InaRISK flood hazard | Published as web map services. It is a **modelled hazard index**. Terms for use inside a third-party app are not stated, and the service has no documented uptime. | Not integrated. Could be added as a "modelled" reference layer once the terms are confirmed with BNPB. |
| Historical flood events | No open, georeferenced event database for Kalimantan was found. The global flood databases (Dartmouth Flood Observatory, Global Flood Database) are coarse and end years ago. | Not integrated. |
| Terrain-based susceptibility (HAND, low-lying areas) | Needs a hydrologically conditioned DEM with flow direction. SRTM over plantations measures the canopy, which shifts heights by 10–30 m between blocks, so a height-above-drainage map from it would be misleading. | **Not built.** A terrain approximation could be misread as an official flood map. |

## What the user can do today

- Use the area report's terrain section (lowest, mean and highest elevation, mean slope) together with the rivers on the topographic basemap. This gives a first look at low-lying blocks.
- The report states that flood risk is not part of it.

## Suggestion for Phase 05

- If the owner obtains BNPB's written consent, add InaRISK as a "Modelled" reference layer.
- Otherwise, consider a server-side HAND computation from a better DEM (for example the Copernicus GLO-30 DSM with a canopy correction), with its method and limits documented.
