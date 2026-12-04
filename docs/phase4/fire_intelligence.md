# WanoMaps — fire intelligence (Phase 04)

## Source (verified 5 December 2026)

NASA FIRMS near-real-time files for Southeast Asia, from four sensors: VIIRS S-NPP, VIIRS NOAA-20, VIIRS NOAA-21 and MODIS.
- The files are public CSVs; no key is needed.
- The live check found 320 detections in Kalimantan over 24 h.
- Details are in `environmental_data_inventory.md`.

## What the app shows

| Feature | Where | Status |
|---|---|---|
| Detections on the map, coloured by age, faint when low confidence | map (since Phase 02) | unchanged |
| Time window 24 h / 48 h / 7 days | Map intelligence, "Area and period" panel | unchanged, explained in one line |
| Tap on a detection: satellite, time (UTC and WIB), confidence, FRP, pixel size | map (since Phase 02) | unchanged |
| **Detections per day** | dataset details of FIRMS | **new** |
| **Detections inside a polygon and within 1 km and 5 km, plus the nearest one** | area report (`area_based_analysis.md`) | **new** |

### Detections per day

- **Counting** (`dailyCounts` in `lib/intel/analysis.dart`): each detection counts on the **local calendar day** of its satellite pass. Every day the window touches is listed; a day with no detection shows 0. Zero is correct here, because the files arrived.
- **Partial days:** the first and last day are only partly inside the window, so they hold fewer passes. The chart says so under the bars.
- **Totals:** next to the chart, the total and the counts of high- and low-confidence detections (`confidenceCounts`).
- **Chart:** `MiniBarChart`, drawn with `CustomPaint`; no new dependency.

## Wording rules kept

- **Not a confirmed fire:** "Satellite heat detections, not confirmed fires", on the map pill, in the details and in the area report.
- **Missing sources:** a satellite file that did not arrive is "missing data", never "no fire" (rule since 0.15.3).
- **Time shown:** each figure shows the time the data was downloaded and how long ago.

## Limitations

- **Pass counts:** a fire seen by three satellites counts three times. The counts are detections, not fires.
- **Pixel size:** a VIIRS pixel is 375 m and a MODIS pixel 1 km. A detection near a block boundary may come from outside the block.
- **Window:** the public files cover at most 7 days. A longer history (the FIRMS archive) needs a map key and is not in Phase 04.
- **Density map:** a hotspot density surface was not built. With 300 to 2,000 points a week in Kalimantan, the point map already shows the clusters, and a density surface would add a model on top of an observation.
