# WanoMaps — testing report (end of Phase 02)

4 December 2026. Flutter 3.50.1, Windows PC, plus an Android 15 emulator (x86_64).

## Automated tests

| Check | Result |
|---|---|
| `flutter analyze` | 0 errors, 0 warnings. 30 infos, all the `material_ui` deprecation notice. |
| `flutter test` | **135 passed, 5 skipped, 0 failed** |
| CI (GitHub Actions: analyze, test, debug APK) | Green on the 0.15.2 runs. The Phase 02 runs are checked after the final push. |

At the start of Phase 02 (0.15.3) there were 130 tests.

The 5 skipped tests are by design:
- **CHIRPS live and all-connectors live:** run with `WANOMAPS_LIVE=1`. Both were run on 4 December 2026 and passed; see `map_intelligence_status.md`.
- **Real client WMP:** run with `WMP_REAL=<path>`. Client data is never committed.
- **Two member-limit tests:** member limits are switched off in this build.

## Tests added in Phase 02 and the bugs they catch

"Fails before the fix" means the test was run against the old code and failed, then passed after the fix.

| Test | Guards against | Fails before the fix |
|---|---|---|
| `import_test`: hostile uid | A `.wmp` with `..` in its uid deleting user folders | Yes |
| `import_test`: package with errors | A broken package replacing a good copy of the project (T4) | Yes |
| `userdata_test`: track never stopped | A track cut off by a crash showing 0 points | Yes |
| `intel_test`: 3 FIRMS tests | A missing satellite file shown as "no fire" | Yes (the error case) |
| `http_cache_test`: maintenance page | An HTML page with HTTP 200 overwriting the FIRMS cache (T6) | Yes |
| `gov_urls_test`: probe group | A dead government server shown as an empty map (T2) | New behaviour |
| `app_info_test` | The version in the app drifting from `pubspec.yaml` | New check |
| `geophoto_test`: same second | Two photos in one second overwriting each other (T7) | Yes |
| `geophoto_test`: elevation line | Elevation printed when off, without GPS, or as 0 when unknown (T7) | New behaviour |
| `print_test`: failed gov layer | A failed government layer in the print legend and credits (T8) | Yes |
| `connectors_live_test` (live) | A connector giving "ok" with nothing to draw, or an error with no reason (T9) | Live check |

## Emulator checks

These were done on the emulator, not on a phone:
- **Google sign-in button:** hidden (T1).
- **SIGAP returning HTTP 500:** the red "Konsesi Hutan · tidak ada data" pill appeared (T2).
- **Print:** an A3 print finished in about 5 s in the release build. The earlier "print hangs" did not happen again.
  - The PDF was pulled from the emulator and checked. GDAL reads EPSG:3857 and the geotransform.
  - Grid, scale, north arrow, legend, CRS block and credits are present.
- **Performance:** start-up, memory and idle network were measured; see `performance_report.md`.

## Physical device verification

**None was done in Phase 02.** No phone result is claimed anywhere in the Phase 02 documents.
These still need a phone:
- battery during a long track;
- GPS accuracy;
- compass;
- camera and stamp;
- print on a phone GPU;
- offline use.

`field_tools_status.md` has a step-by-step list for the owner.

## Not testable automatically

- **The map itself:** the MapLibre platform view cannot be unit-tested. It is checked on the emulator.
- **Supabase sign-in against the real project:** not run, so that production data is never touched.
