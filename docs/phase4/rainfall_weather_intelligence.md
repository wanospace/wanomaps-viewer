# WanoMaps — rainfall and weather intelligence (Phase 04)

## Sources (verified 5 December 2026)

| Dataset | Kind | Live result |
|---|---|---|
| CHIRPS v3 monthly rainfall, plus CHPclim normals for "% of normal" | observation (satellite and stations) | October 2026; November is not published yet (expected in the third week of December) |
| NASA GPM IMERG Early, newest half hour | observation | picture of 10:30 UTC on 4 December |
| Open-Meteo forecast | **forecast** | unit-tested with recorded answers; not in the live test |

## What the app shows

| Feature | Where | Status |
|---|---|---|
| Monthly rainfall map, total or % of normal, any of the last 24 months | map + CHIRPS details | unchanged |
| Value at a tapped point | map | unchanged |
| Rain now (IMERG) with the half hour named | map | unchanged |
| Weather forecast for the map centre, labelled **Forecast** | Map intelligence → Forecast | unchanged |
| **Monthly rainfall over a polygon: mean, range, % of normal** | area report | **new** |

### Rainfall over a polygon

- **Calculation** (`gridStats` in `lib/intel/analysis.dart`): the CHIRPS cells whose centre lies inside the polygon are averaged. The mean is unweighted, because CHIRPS cells differ in area by less than 0.2 % across Kalimantan. The report also shows the lowest and highest cell.
- **% of normal:** the mean is divided by the mean of the CHPclim normal over the same cells. This is shown only when the normal was loaded ("compared with normal" mode); otherwise the report says "normal not loaded" instead of guessing.
- **Small blocks:** a block smaller than one cell (about 5.5 km) gets the value of the cell under its centre. The report says this in a sentence.
- **Source line:** the report names the month and says the value is a satellite and station estimate, not a rain gauge on site.

## Observed versus forecast

- The weather sheet carries the **Forecast** tag and colour.
- The rainfall maps and the area report carry the **Observation** tag.
- Forecast values never appear in the area report.

## Not done

| Feature | Reason |
|---|---|
| Daily and weekly rainfall totals | Needs IMERG daily values, which require a NASA Earthdata login (GES DISC). A shared login in the app is not acceptable. |
| Rainfall time series | Each month is a separate download of about 3 MB for Indonesia. A 12-month series for one place would be 36 MB. A per-point series service would be needed (Phase 05). |
| BMKG | No documented open API for gridded rain or forecasts suitable for app use. |
