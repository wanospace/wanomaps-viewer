# WanoMaps — Phase 02 changelog

Plan: [phase2_implementation_plan.md](phase2_implementation_plan.md), approved 4 Dec 2026. The shapefile claim was removed, not implemented.
Status words used below:
- **Completed**
- **Improved**
- **Partially implemented**
- **Not implemented**
- **Requires physical device verification**

## 0.16.0 — first batch (T1, T3, T4, T5, T6)

| Task | Problem | Change | Files | Tests | Status |
|---|---|---|---|---|---|
| T1 Google sign-in hidden | The unfinished Google flow could be entered | `kGoogleSignInEnabled = false`: the button and its "or with email" divider are hidden, and `signInWithGoogle` refuses when off. Supabase config, tables, RLS and the Google code are kept; set it to `true` to bring Google back. | `lib/account/account.dart`, `account_screen.dart` | analyze; i18n test | Completed (account screen on a device not re-checked) |
| T3 Shapefile claim | About said "shapefiles", but no reader exists | Text now lists the formats that work: WMP, PDF, GeoJSON, KML/KMZ, GPX, MBTiles | `lib/app/whats_new.dart`, `i18n_id_data.dart` | i18n test | Completed |
| T4 Failed import not installed | A package with errors was installed anyway, **replacing a good copy** of the same project | When any Package error exists, the temporary folder is deleted and nothing is installed | `lib/projects/import_service.dart` | `import_test.dart`: fails before the fix (bad package replaced the good one), passes after | Completed |
| T5 Online checks paused in background | The map sent a HEAD request every 30 s even with the screen off (about 960 per 8 h of tracking) | `AppLifecycleListener` stops the timer on hide and restarts it on show (same pattern as `intel_controller.dart`) | `lib/map/map_screen.dart` | none possible (MapLibre screen); code review | Improved; **requires physical device verification** (battery) |
| T6 Cache kept on broken answers | An HTML maintenance page sent with HTTP 200 replaced the cached FIRMS data, so the offline copy was lost | `HttpCache.get(accept:)`: a rejected body counts as a failed download and the last good copy is served, marked old. FIRMS requires its CSV header. | `lib/intel/http_cache.dart`, `connectors/firms.dart` | `http_cache_test.dart` (local HTTP server): fails before, passes after | Completed |

Release checks:
- `flutter analyze`: no errors or warnings (30 infos, all the `material_ui` deprecation).
- `flutter test`: all tests pass (count in `testing_report.md` at the end of Phase 02).
- Release APK built.

Physical-device checks of these changes: none yet.

## 0.16.1 — second batch (T2, T7–T12)

| Task | Problem | Change | Files | Tests | Status |
|---|---|---|---|---|---|
| T2 Print timeout | Print stopped at the 120 s snapshot limit on the emulator | Not reproducible in the 0.16.0 release build: A3 print finished in about 5 s. The PDF was checked with GDAL (EPSG:3857, geotransform) and visually. The `libEGL no current context` log line remains and is harmless. No code change. | — | `print_test.dart`; emulator | Completed (emulator); print on a phone **requires physical device verification** |
| T7 Camera | Elevation only in EXIF; two photos in one second overwrote each other | Optional "Elevation N m (GPS)" stamp line (setting, off by default; only with a GPS fix; never 0 when unknown). Same-second photos get `_2`, `_3`. Encode time measured (about 1.0 s for 2560×1920); left as is. | `geophoto_core.dart`, `geophoto.dart`, `marker_photos.dart`, `settings.dart`, `settings_screen.dart` | `geophoto_test.dart` (same-second test fails before the fix) | Completed; camera on a phone **requires physical device verification** |
| T8 Print correctness | A government layer whose server failed was still in the print legend and credits | `LayerResult.drawn` is the one rule for "on the map"; used by the legend and the credits | `dataset.dart`, `print_content.dart`, `map_screen.dart` | `print_test.dart`: fails before, passes after | Completed |
| T9 Map Intelligence | Status not checked against the live servers | Live test of all 11 connectors (paused ones included); all OK on two runs. One short BIG outage was seen and shown honestly. | `test/integration/connectors_live_test.dart` | live test | Completed; see `map_intelligence_status.md` |
| T10 Performance | Never measured | Start-up, memory, idle network and APK size measured on the emulator | — | — | Completed (emulator); see `performance_report.md` |
| T11 Tests | Gaps in import, cache, FIRMS, photos, print | 135 tests pass (130 at the start of Phase 02) | `test/` | — | Completed; see `testing_report.md` |
| T12 Docs | — | `core_gis_status`, `field_tools_status`, `map_intelligence_status`, `performance_report`, `testing_report`, `phase3_recommendations` | `docs/phase2/` | — | Completed |

Physical-device checks of Phase 02: none yet. The owner's list is in `field_tools_status.md`.

## Stabilization & Production Readiness brief

Readiness report: [phase2_readiness.md](phase2_readiness.md), approved 4 December 2026 (order A → B → C → D1 → E1 → CI → release).

| Task | Problem | Change | Files | Checks | Status |
|---|---|---|---|---|---|
| A Release signing | Release APKs were signed with the debug key | Release builds use `android/key.properties` when it has all four values. Without it, they fall back to the debug key with a Gradle warning, so CI and other PCs still build. A wrong keystore path fails the build. `*.keystore` added to the root `.gitignore`. Owner guide written. | `android/app/build.gradle.kts`, `.gitignore`, `release_signing_guide.md` | No file → `CN=Android Debug` and the warning. Throwaway keystore → its certificate. Missing keystore → build fails. Debug APK builds. | Completed (build side). **Owner:** create the keystore. Testers reinstall once. |
| B Authentication | Offline sign-out showed "No internet connection" although the user was already signed out. The privacy text mentioned Google while the button was hidden. | Ignore the server-call failure once the session is gone on the phone. Show the Google sentence only when `kGoogleSignInEnabled`. `authentication_status.md` written: code review, read-only server check (`delete_my_account`, RLS, auth settings), emulator deep-link test, dashboard steps, 15-step phone test. | `lib/account/account.dart`, `account_screen.dart`, `i18n_id*.dart`, docs | analyze; 135 tests; emulator deep link | Completed (code side). Live auth flow **requires physical device verification**. Silent failure of expired links: open (needs approval). |
| C Physical device checklist | No single phone test list for Phase 02 | `physical_device_test_checklist.md`: the brief's 12 features plus Report 10, each with steps, expected result, automated coverage and an evidence column | docs | — | Completed (document). Phone results: **none yet**. |
| D1 Land cover probe | When Esri was down, land cover drew an empty map with a normal green pill | One small image is requested first, reusing `probeGovTiles`. On failure: red "… · no data" pill, and the layer is left out of the print legend (`drawn`). Tiles are kept for the next try. | `connectors/landcover.dart`, `map_screen.dart`, `print_content.dart` | `rain_landcover_weather_test.dart`: fails before, passes after; 136 tests pass; live check OK | Completed |
| E1 Large WMP | Memory and time with a real large project were never measured | Measured on the emulator and the PC with the owner's Builder package (32 MB, 2,033 features): open about 9 s, +34 MB, no growth over 3 reopenings, PC import 8.9 s (mostly the display copy of 3 large polygon layers). No code change. | `performance_report.md` | — | Completed (measurement). Phone import time **requires physical device verification**. |
| CI upkeep | `checkout@v4` and `setup-java@v4` ran on deprecated Node 20 | `checkout@v7`, `setup-java@v6`, `upload-artifact@v7` (latest majors on 4 December 2026). Steps unchanged. | `.github/workflows/ci.yml` | CI #20: green, 136 tests, no Node 20 warnings, debug APK artifact uploaded | Completed |

## 0.16.2 — test release (debug-signed)

Contains Tasks B and D1. Signed with the **debug key** on the owner's request, because the release keystore is not created yet. It updates over 0.16.1 normally. The first release-signed version will need the one-time reinstall described in `release_signing_guide.md`.

Checks:
- 136 tests pass.
- Emulator: installs over 0.16.1; version 0.16.2; no crash; the privacy text is in Indonesian without Google.
- Phone checks: none yet.

## 0.16.3 — first release-signed APK

Same app as 0.16.2, now signed with the owner's release key (Task A completed end to end).

Checks:
- 136 tests pass.
- `apksigner` shows the owner's certificate, not `Android Debug`.
- On the emulator: the update over 0.16.2 is refused (signature mismatch, expected); a fresh install runs; an update with the same key installs.

Testers: export markers and tracks, uninstall the old WanoMaps, then install 0.16.3. This happens once.
