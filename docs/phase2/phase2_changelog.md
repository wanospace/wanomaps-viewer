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
