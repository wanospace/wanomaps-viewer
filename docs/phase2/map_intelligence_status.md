# WanoMaps — Map Intelligence status (Phase 02, T9)

Checked 4 December 2026 from a PC on a home connection, area Kalimantan, window 24 h.
Tool: `test/integration/connectors_live_test.dart` (runs only with `WANOMAPS_LIVE=1`). It calls
every connector the app uses, including the two paused government layers, and prints one line per connector.
The test also checks two rules:
- an error always carries a reason;
- an "ok" result always has something to draw.

These are automated network checks from a PC, not checks on a phone.

## Results

Three runs were made. In the first run, four BIG Satu Peta layers failed in about 240 ms. The app's message for them was "The server did not answer".
In the next two runs, a few minutes later, all 11 connectors were OK.
A direct request to the same BIG export URL also returned `200 image/png`. So the first failure was a short outage at BIG, not an app fault.
During that outage the app would show the red "… · no data" pill (T2). It would not show an empty map as "nothing here".

| Connector | Source | Live result (runs 2 and 3) | Time | Status |
|---|---|---|---|---|
| Fire hotspots | NASA FIRMS SE Asia CSV (VIIRS S-NPP, NOAA-20, NOAA-21, MODIS) | ok, 314 detections in Kalimantan | 5.9–6.7 s | Completed |
| Rain rate | NASA IMERG tiles | ok, picture of 03:30 UTC | ~1 s | Completed |
| Land cover | Esri / Impact Observatory Sentinel-2 10 m tiles | ok, 2025 | 1 ms (tile URL only, no request) | Completed. The server is not probed before showing; see "Gaps". |
| Monthly rainfall | CHIRPS v3 (UCSB) GeoTIFF | ok, October 2026 | 3.5–8 s (~3 MB) | Completed |
| Aquifer productivity | Badan Geologi / BIG Satu Peta | ok | 0.6 s | Completed |
| Aquifer lithology | Badan Geologi / BIG Satu Peta | ok | 0.15 s | Completed |
| PIPPIB 2026-II | Kementerian Kehutanan (Planologi) | ok | 0.3–0.4 s | Completed |
| Forest concessions PBPH | KLHK SIGAP (GeoServer) | ok | 0.7–0.9 s | Completed. SIGAP returned HTTP 500 once during Phase 02; the probe showed "no data" correctly. |
| Mining permits (WIUP) | ESDM / BIG Satu Peta | ok | 0.13–0.16 s | Completed |
| Oil palm permits | BIG Satu Peta | ok | ~1.1 s | Paused in the app (`kPausedGovLayers`) on the owner's decision; the server works. |
| HGU and oil palm cover | PITTI / BIG Satu Peta | ok | ~0.15 s | Paused in the app on the owner's decision; the server works. |

## What changed in Phase 02 for Map Intelligence

- **T2:** a government server is asked for one small image before its layer is shown. If it gives no image, the pill turns red with "no data". The empty map is never presented as "no permits here".
- **T6:** an HTML error page sent with HTTP 200 no longer replaces the cached FIRMS file.
- **0.15.3:** a FIRMS satellite file that did not arrive is reported as missing data, not as "no fire".
- **T8:** a government layer whose server failed is left out of the print legend and credits.
- **Rule used everywhere:** a missing answer is never shown as zero or as a safe condition. FIRMS detections are labelled "Satellite heat detections, not confirmed fires".

## Gaps

- **Land cover:** fixed in Phase 02 Task D1. The Esri tiles are now probed like the government maps, and an outage shows a red "Land cover … · no data" pill. Live check: OK, about 2.8 s for the first probe, then cached for 10 minutes.
- **Rain rate:** before showing, the app asks NASA GIBS for the latest picture time. If GIBS is down, the result is an honest error. A failure of the tile server alone, while the time list still answers, is not detected.
- **Not covered by the live test:** point readers (weather, elevation, place names). They have their own unit tests with recorded answers.
- **Not checked on a physical phone:** behaviour on a slow mobile network, and on a network that drops mid-download. **Requires physical device verification.**
