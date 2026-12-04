# WanoMaps — physical device test checklist (Phase 02, Task C)

For the owner or a field tester on a **real Android phone**. This checklist merges the Phase 01 Report 10 checklist with the 12 priority features of the Phase 02 brief.

Rules:
- Mark each line ✓ (works), ✗ (fails: write what you saw) or — (not tested).
- Add evidence where the "Evidence" column asks for it: a screenshot, a file, or a number. A line without evidence counts as not verified.
- Nothing on this list has been verified on a phone yet (4 December 2026). The "Automated" column says what tests or the emulator already cover, so a failure here points to the phone itself (hardware, Android version, power saving), not the logic.

## Test record

| Field | Value |
|---|---|
| Phone model | |
| Android version | |
| WanoMaps version (Settings → About) | Use the first **release-signed** APK (0.16.2), which also has the Task B fixes. See `release_signing_guide.md` for the one-time reinstall. |
| Date, place (city / field site) | |
| Tester | |
| Network | SIM data / Wi-Fi / none |

**Before you start:**
- Export markers and tracks if the phone has an older WanoMaps.
- Copy a real `.wmp` project and a GeoPDF to the phone.
- Charge the phone to 100% for test 6.

## 1. GPS position and accuracy

Automated: smoothing logic (`gps_smooth_test.dart`). Emulator: fake GPS only.

| # | Steps | Expected | Result | Evidence |
|---|---|---|---|---|
| 1.1 | Stand in the open for 1 minute; tap the GPS button | The blue dot sits where you stand; the accuracy circle shrinks to a few metres | | Screenshot + the accuracy number |
| 1.2 | Compare the coordinates with another app (Google Maps or Avenza) at the same spot | Difference under about 10 m | | Both values |
| 1.3 | Walk 50 m in a straight line | The dot follows smoothly, without jumps | | |
| 1.4 | Go under trees or next to a building | The circle grows; the position does not jump far away | | |
| 1.5 | Turn location off in Android settings, open WanoMaps | A clear message, no crash | | Screenshot |

## 2. Compass and heading

Automated: none (sensor). Code review only.

| # | Steps | Expected | Result | Evidence |
|---|---|---|---|---|
| 2.1 | Hold the phone flat, point it at a known landmark or a real compass's north | The arrow points the same way, within about 10° | | Photo of both |
| 2.2 | Switch to heading-up; turn around slowly | The map turns with you and does not spin wildly | | |
| 2.3 | Tilt the phone to about 45° | The heading stays stable (tilt compensation) | | |
| 2.4 | Turn the phone to landscape | The heading is still correct | | |

## 3. Marker creation

Automated: storage and export (`userdata_test.dart`, `utm_test.dart`).

| # | Steps | Expected | Result | Evidence |
|---|---|---|---|---|
| 3.1 | Add a marker at the GPS position | Marker at your position, saved | | |
| 3.2 | Add a marker at the crosshair | Marker at the crosshair | | |
| 3.3 | Add a marker from UTM coordinates you know | Marker at the right place | | Coordinates typed |
| 3.4 | Close the app from recent apps, open it again | All markers are still there | | |

## 4. Geotagged camera and coordinate stamp

Automated: stamp text, EXIF write/read, same-second photos, elevation line (`geophoto_test.dart`).

| # | Steps | Expected | Result | Evidence |
|---|---|---|---|---|
| 4.1 | Open a marker → take a photo | The photo is saved to the marker and appears in the phone gallery (WanoMaps album) | | |
| 4.2 | Look at the stamp | Title, place name (when online), date and time, coordinates, UTM; text readable | | The photo |
| 4.3 | Take two photos quickly, one after the other | Both are kept | | |
| 4.4 | Settings → turn on "Write the elevation on the photo", take a photo | Line "Elevation N m (GPS)"; compare with a known height | | Photo + known height |
| 4.5 | Take a photo in portrait and one in landscape | Both are the right way up, stamp included | | |
| 4.6 | Time from shutter to "saved" | About 1–3 s | | Seconds |

## 5. EXIF GPS metadata

Automated: EXIF is written and read back (`geophoto_test.dart`).

| # | Steps | Expected | Result | Evidence |
|---|---|---|---|---|
| 5.1 | Open the photo in the gallery → details | Location shown at the right place | | Screenshot |
| 5.2 | Copy the photo to a PC; open its properties or load it in QGIS (Import geotagged photos) | Latitude and longitude match the marker; the date is correct | | |

## 6. Background tracking with the screen off

Automated: recovery of a track that was never stopped (`userdata_test.dart`); the online check stops in background (code, emulator network count).

| # | Steps | Expected | Result | Evidence |
|---|---|---|---|---|
| 6.1 | Battery at 100%. Start tracking, screen off, phone in pocket, walk 30 min to 2 h | The track is complete when you look again; no straight gaps across the route | | Screenshot of the track |
| 6.2 | Note the battery used | Write it down: % used per hour | | % / hour |
| 6.3 | Turn on the phone's power saving and repeat for 15 min | Note whether points stop (some phones kill background GPS) | | |
| 6.4 | During tracking, close WanoMaps from recent apps, open it again | The track is in the list with its points and distance | | |
| 6.5 | Stop the track | Distance, time and elevation summary are shown | | |

If 6.1 or 6.3 shows gaps, the phone's battery optimisation may be stopping WanoMaps. Note the phone brand, because Xiaomi, Oppo, Vivo and Samsung behave differently.

## 7. Elevation profile

Automated: elevation lookup (`elevation_test.dart`).

| # | Steps | Expected | Result | Evidence |
|---|---|---|---|---|
| 7.1 | Open a recorded track → elevation profile | A profile appears; the hills match the route you walked | | Screenshot |
| 7.2 | Compare highest/lowest values with a known place | Within about 30 m (the DEM is coarse and measured on top of trees) | | |

## 8. PDF map printing (A4 and A3)

Automated: layout, scale, grid, legend, georeference, failed-layer legend (`print_test.dart`). Emulator: A3 printed in about 5 s; GDAL read the georeference.

| # | Steps | Expected | Result | Evidence |
|---|---|---|---|---|
| 8.1 | Print A4 landscape with a WMP and a data layer on | Done in under 2 min; the PDF opens | | The PDF |
| 8.2 | Print A3 portrait | Same | | The PDF |
| 8.3 | Check the sheet | Title, legend (no PDF file names), scale, scale bar, north arrow, degree grid, coordinate system, credits; nothing overlaps | | |
| 8.4 | Open the PDF in Avenza or QGIS | The map lies at the right place | | Screenshot |
| 8.5 | Print with flight mode on | Works with what is on screen; no layer marked "no data" in the legend | | |

## 9. Export GPX / KML / KMZ / GeoJSON

Automated: file content (`userdata_test.dart`).

| # | Steps | Expected | Result | Evidence |
|---|---|---|---|---|
| 9.1 | Export markers and a track as GPX, KML, KMZ and GeoJSON | Each file is created and can be shared (WhatsApp, Drive, email) | | The 4 files |
| 9.2 | Open each file in QGIS or Google Earth | Points, lines and names at the right places; GeoJSON keeps all attributes | | Screenshot |

## 10. Offline WMP and GeoPDF (flight mode)

Automated: WMP reader and import (`wmp_core_test.dart`, `import_test.dart`), GeoPDF (`geopdf_test.dart`).

| # | Steps | Expected | Result | Evidence |
|---|---|---|---|---|
| 10.1 | Flight mode on. Import a real `.wmp` from Builder | All layers load; the import report shows 0 errors | | Screenshot of the report |
| 10.2 | Compare styles with QGIS | Same colours and categories; block labels readable at zoom 15+ | | |
| 10.3 | Tap a feature | Full attributes and a yellow highlight | | |
| 10.4 | Open a GeoPDF | It sits exactly on top of the WMP | | |
| 10.5 | Import KML, GPX and GeoJSON files | Shown with name labels; tapping identifies them | | |
| 10.6 | Use an offline MBTiles basemap | Shown without internet | | |

## 11. Government data layer failure handling

Automated: probe and red "no data" pill (`gov_urls_test.dart`). Live check: 11 of 11 connectors OK on a PC (`map_intelligence_status.md`). Emulator: SIGAP HTTP 500 showed "no data".

| # | Steps | Expected | Result | Evidence |
|---|---|---|---|---|
| 11.1 | Online, East Kalimantan area: turn on Hydrogeology, PIPPIB II, PBPH, Mining permits | Each shows data, or a red "… · no data" pill | | Screenshot |
| 11.2 | Flight mode, turn on a government layer | Red "no data" (or "offline") pill; never an empty map with a normal pill | | Screenshot |
| 11.3 | Turn on FIRMS online | Points shown with their age; they match the FIRMS website | | |
| 11.4 | Flight mode, open FIRMS again | Old copy shown and marked as old | | |
| 11.5 | Look in the catalogue | Oil palm permits and HGU do **not** appear (paused) | | |
| 11.6 | Slow network (one signal bar): open the map with layers on | The map stays usable; no crash or freeze | | |

## 12. Supabase authentication

Full 15-step procedure: `authentication_status.md` → "Phone test". Do dashboard steps 1 and 3 there first.

| # | Steps | Expected | Result | Evidence |
|---|---|---|---|---|
| 12.1 | Steps 1–5 (sign up, confirm on the same phone, restart, reboot) | Signed in and stays signed in | | |
| 12.2 | Steps 6–9 (sign out, wrong password, flight-mode sign out) | Clear messages; no false error offline | | |
| 12.3 | Steps 10–12 (reset password, change name) | Works through the email link | | |
| 12.4 | Steps 13–15 (delete account, old link) | Account gone; files stay on the phone | | |

Google sign-in is not tested in Phase 02. It is switched off until the release key and the Android OAuth client exist.

## 13. General

| # | Steps | Expected | Result | Evidence |
|---|---|---|---|---|
| 13.1 | Phone language Indonesian | Every screen is in Indonesian | | Screenshot of anything in English |
| 13.2 | Dark theme on | All text readable | | |
| 13.3 | What's new after an update | Shows only the newest version | | |
| 13.4 | Install the next APK over this one (same key) | Projects, markers, tracks and photos are kept | | |
| 13.5 | Outdoors in sunlight | Map controls and the coordinate panel readable | | |

## After the test

Send back:
- this file with the Result and Evidence columns filled in;
- the screenshots;
- the printed PDFs;
- the exported files.

Each ✗ becomes a task with the phone model and Android version attached. Only lines with evidence will be written as "verified on a physical device" in the Phase 02 documents.
