# WanoMaps — vegetation and land-cover intelligence (Phase 04)

## What exists

| Dataset | Kind | Status |
|---|---|---|
| Land cover 10 m (Impact Observatory / Microsoft / Esri), yearly 2017–2025 | historical | on the map, with a chosen year and a legend; probed before showing (since Phase 02) |
| Sentinel-2 cloudless 2023 (EOX) | historical photo | basemap |

## Audit of the brief's items

| Item | Finding | Phase 04 decision |
|---|---|---|
| **Land-cover shares inside a polygon** | The land-cover service sends **coloured map tiles**. The class values are not available without the Esri image service (ImageServer `computeHistograms`). That service needs an ArcGIS key for programmatic use. Reading colours back from tiles is unreliable at tile edges and after anti-aliasing. | **Not done.** The area report says that land-cover shares are not included. |
| **NDVI / vegetation condition** | Needs Sentinel-2 red and near-infrared bands. Options: Copernicus Data Space or Sentinel Hub, which need an account and an OAuth key, or full scenes from AWS (hundreds of MB per scene). An API key in the app would break the rule against keys in client code. | **Not done.** |
| Vegetation change detection | Depends on NDVI or on class values. | Not done. |
| Cloud contamination, acquisition dates, seasonal effects | Apply to NDVI. | Documented for the future design. |

## Recommendation (Phase 05)

- **A small backend function** (for example a Supabase Edge Function) holds the key. It computes per-polygon statistics server-side:
  - land-cover class shares from the Esri image service
  - median NDVI from cloud-masked Sentinel-2 over a chosen period
- **Every value carries metadata:** the acquisition dates, the share of the block that was cloud-free, and the resolution.
- **The app shows NDVI as "vegetation index", never as productivity or health.** It always sits next to the dates and the cloud-free share.
- **Caching:** results are cached per polygon and period, so the field app works offline after one sync.
