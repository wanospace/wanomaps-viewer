# WanoMaps — Phase 02 readiness report (Stabilization & Production Readiness)

Date: 4 December 2026. Basis: `main` at `115d821` (version **0.16.1+20**), clean working tree, CI run #14 green.
This report is the current-state revalidation the brief asks for. No source code was changed while writing it.

Labels:
- **Verified** = checked by an automated test, the emulator, or by reading the code; the evidence is named.
- **Pending** = needs the owner or a physical Android phone.

## 1. What already happened after 0.15.2 (do not repeat)

| Version | Done | Evidence |
|---|---|---|
| 0.15.3 | Hostile `.wmp` uid refused; unstopped tracks recovered; a missing FIRMS satellite file is not "no fire" | 3 tests, 2 fail without the fix |
| 0.16.0 | Google sign-in hidden (`kGoogleSignInEnabled = false`, reversible); broken import never installed; online check paused in background; a rejected download never replaces the cache; shapefile claim removed | Tests + emulator |
| 0.16.1 | Optional GPS elevation on photo stamps; same-second photos kept; failed government layer left out of the print legend and credits; live check of all 11 data connectors; performance baseline; Phase 02 status docs | `docs/phase2/*.md` |

Tests: **135 passed, 5 skipped** by design. `flutter analyze`: 0 errors, 0 warnings.

From the Phase 01 audit list, still open:
- **R1:** release signing (Task A).
- **Baseline test on a physical phone (Report 10):** none done yet (Task C).
- **R7:** non-commercial licences (EOX Sentinel-2, Open-Meteo). This is a legal decision for the owner. It is outside this brief.
- **R8:** `map_screen.dart` is large. Out of scope: no large refactors.

## 2. Release signing (Task A)

| Check | Finding | Status |
|---|---|---|
| `android/app/build.gradle.kts` | `release { signingConfig = signingConfigs.getByName("debug") }`: release APKs are signed with the **debug key**. | Verified: problem confirmed |
| Release keystore on this PC | None found. The only keystore is `~/.android/debug.keystore`. | Verified |
| Git ignore | `android/key.properties` (in `android/.gitignore`) and `*.jks` are ignored | Verified |
| Application ID | `com.wanospace.wanomaps_viewer`; the TODO comment is still there | Verified |

**Important consequence:** every APK sent so far (0.15.x–0.16.1) is debug-signed. The first release-signed APK **will not install over them**: Android refuses an update signed with a different key. Testers must:
1. export their data (GPX/KML, photos);
2. uninstall the old app;
3. install the new one.

This happens once, and it is better done now, before more people install the app.

## 3. Authentication (Task B), read from the code

| Item | Finding | Status |
|---|---|---|
| Client setup | `Supabase.initialize` with PKCE. The session and the PKCE verifier are kept in secure storage (`_SecureSessionStorage`, `_SecurePkceStorage`). The URL and publishable key come from `--dart-define-from-file=config/supabase.json` (ignored by Git). | Verified (code) |
| Build config keys | `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `GOOGLE_WEB_CLIENT_ID`. These are public client values: no service key and no secret. | Verified (key names only; values not read) |
| Email sign-up / sign-in / reset | `signUp` (with `emailRedirectTo`), `signIn`, `resetPasswordForEmail` (with `redirectTo`). Errors are mapped to plain messages (`_authMessage`). Password rule: 8+ characters, letters and digits (tested). | Verified (code + 1 test); live flow **Pending** |
| Deep link | Manifest intent filter `com.wanospace.wanomaps://login-callback` = `kAuthRedirect` | Verified (code); the redirect URL is **not yet allow-listed** in Supabase (owner) |
| Session persistence | Restored from secure storage at start; `onAuthStateChange` updates the UI | Verified (code); after a reboot on a phone: **Pending** |
| Logout | `auth.signOut()`, plus Google sign-out when used | Verified (code) |
| Account deletion | RPC `delete_my_account` (SECURITY DEFINER, deletes only the caller), then local sign-out and secure-storage cleanup. Files on the phone stay. | Verified (code + Phase 01 RLS review); live **Pending** |
| Google native sign-in | Code present (`google_sign_in` 7.2, `serverClientId` = web client ID), but **switched off**. It cannot work until three things exist: an Android OAuth client with the **release SHA-1** (needs Task A first), the Google provider enabled in Supabase, and the redirect URL allow-listed. | Not working, by design; **Pending** |
| Supabase dashboard (owner) | Allow-list the redirect URL; turn on leaked-password protection; later, the Google provider | **Pending** |

## 4. CI and tests

| Item | Finding |
|---|---|
| Workflow | `.github/workflows/ci.yml` on push and pull request: analyze, `flutter test`, debug APK. Flutter pinned to 3.50.1, Java 21. |
| Recent runs | #13 and #14 green. #12 (0.15.3) failed **after** its 130 tests had passed, in a later step; the next run was green. The log needs a GitHub sign-in, so the exact cause was not read. |
| Warnings | `actions/checkout@v4` and `setup-java@v4` run on deprecated Node 20. They still work. Updating them to v5 is a small change. |
| Not in CI | The release build. Signing must stay local: CI never sees the keystore. |

## 5. Data reliability (Task D)

Already in place, with tests:
- A failed government server shows red "no data" (T2, probe).
- A failed FIRMS file is reported as missing data, not as zero.
- An HTML error page never replaces the cache (T6).
- An old copy is marked as old.
- A layer that drew nothing is left out of print (T8).

Live check: 11 of 11 connectors OK (`map_intelligence_status.md`).

One gap: **land cover tiles are not probed**. When Esri is down, the layer is empty with no warning.

## 6. Performance (Task E)

Emulator baseline (`performance_report.md`):
- start-up 1.4–1.8 s once the app files are cached (5.2 s on the very first start);
- memory 188 MB PSS;
- APK 37 MB.

Not yet measured:
- memory with a **large real WMP** open;
- tile loading over a slow network.

Battery must be measured on a phone.

## 7. Proposed order

Each step is small and reported before the next.

| # | Task | Change | Files | Risk | Owner action |
|---|---|---|---|---|---|
| 1 | **A. Release signing** | `build.gradle.kts` reads `android/key.properties` when present and signs release builds with it. Without it, release falls back to the debug key with a clear Gradle warning, so CI and local builds keep working. Plus `release_signing_guide.md` (create the keystore with `keytool`, back it up, fill `key.properties`). | `android/app/build.gradle.kts`, docs | Low for the build. **Once:** reinstall for testers (§2). | Create the keystore and passwords yourself; never send them |
| 2 | **B. Auth status + manual test** | No code change, unless the review finds a bug. `authentication_status.md` with the dashboard steps and a step-by-step phone test (sign-up, confirmation link, sign-in, restart, logout, reset password, delete account). | docs | None | Allow-list the redirect URL; turn on leaked-password protection; run the phone test |
| 3 | **C. Physical device checklist** | `physical_device_test_checklist.md`: Report 10 plus the brief's 12 features. Each item has steps, the expected result and a column for evidence (screenshot or file). Automated coverage is listed next to each item. | docs | None | Run it on a phone |
| 4 | **D1. Probe land cover** (optional) | Reuse `probeGovTiles` before showing land cover, the same as government layers | `landcover.dart` + 1 test | Low | — |
| 5 | **E1. Large WMP measurement** | Memory and open time with the real Builder `.wmp` on the emulator (local file, never committed). Fix only if the numbers show a problem. | — | None | — |
| 6 | CI upkeep (optional) | `checkout@v5`, `setup-java@v5` | `ci.yml` | Very low | — |
| 7 | Release 0.16.2 | First **release-signed** APK, once the owner has a keystore. `phase2_changelog.md` updated. | — | See §2 | Uninstall the old app first |

Google sign-in stays off in this phase. It can come back after steps 1–2 and the owner's Google Cloud and Supabase setup.

Out of scope, as the brief says: UI redesign, new datasets, AI, WebGIS, multi-tenant, DinamikaMaps, large refactors.
