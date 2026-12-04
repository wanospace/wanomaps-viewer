# WanoMaps — field tools status (end of Phase 02)

Version 0.16.x, 4 December 2026.
- **U** = automated test.
- **E** = checked on the Android emulator. The emulator's GPS, compass and camera are simulated.
- **Phone** = requires physical device verification. No phone checks were made in Phase 02, so every field tool still needs one.

| Tool | What it does | Evidence | Status |
|---|---|---|---|
| GPS position | Live dot with accuracy circle. The position is smoothed to stop jitter. | `gps_smooth_test.dart` (3) | Completed. **Requires physical device verification** (accuracy, update rate). |
| Compass | Tilt-compensated heading from the accelerometer and magnetometer. Declination is not corrected (under ±2° in Indonesia). | Code review | Completed. **Requires physical device verification.** |
| Track recording | Records points to `points.csv` and writes a summary on Stop. A track that was never stopped (app killed, battery dead) is recovered when the list opens (0.15.3). | `userdata_test.dart`: the recovery test fails without the fix | Completed. **Requires physical device verification** (8-hour run, screen off). |
| Battery: background checks | The 30 s online check stops while the app is hidden (T5) | Code review; emulator network count drops in background (see `performance_report.md`) | Improved. **Requires physical device verification.** |
| Elevation profile | Elevation along a track from the DEM | `elevation_test.dart` (3) | Completed |
| Camera with stamp | Photo stamped with title, place, time, coordinates and UTM. The GPS position goes into EXIF. | `geophoto_test.dart` (4): EXIF read back | Completed. **Requires physical device verification** (camera, orientation). |
| Elevation on the stamp (T7) | Optional line "Elevation N m (GPS)". Off by default because GPS height is rough. Shown only with a GPS fix; never shown as 0 when unknown. | `geophoto_test.dart` | Completed |
| Photos taken in the same second (T7) | Second file gets `_2`, `_3`…; nothing is overwritten | `geophoto_test.dart`: two photos in one second | Completed |
| Photo encode time | About 1.0 s for 2560×1920 (PC). No faster path without a native library. | Benchmark | Measured; left as is |
| Point readings | Weather, rainfall, land cover and elevation at a tapped point | `point_reading_test.dart` (3), `rain_landcover_weather_test.dart` (13) | Completed |
| Measure / draw in the field | See `core_gis_status.md` | `tools_test.dart` | Completed |
| Offline work | Offline raster basemaps (MBTiles). The last Map Intelligence data is kept and marked as an old copy. | `intel_test.dart` cache test, `http_cache_test.dart` | Completed. Offline use in the field **requires physical device verification**. |

## Owner checks on a phone (suggested list)

1. Walk 1–2 km with tracking on and the screen off. Check that the track is complete and note the battery used.
2. Kill the app during tracking, open it again, and check that the track is in the list with its points.
3. Take two photos quickly on one marker. Check both are saved, the stamp text and the GPS position in the gallery.
4. Turn on "Write the elevation on the photo". Compare the stamped height with a known height.
5. Print an A4 map on the phone and open the PDF in Avenza or QGIS to check its position.
6. Turn on flight mode and check that the offline basemap and the old Map Intelligence copy still show.
