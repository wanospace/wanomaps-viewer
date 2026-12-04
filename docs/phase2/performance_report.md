# WanoMaps — performance report (Phase 02, T10)

Measured 4 December 2026. Build: release 0.16.0, x86_64 APK.
Device: Android 15 emulator, 2.5 GB RAM, GPU on the PC.
**An emulator is not a phone.** These numbers are a baseline for comparing versions. They do not predict a real phone. Every row marked "phone" **requires physical device verification**.

## Start-up

Command: `am start -W`, after `force-stop`, five runs.

| Run | TotalTime |
|---|---|
| 1 (first start, files not yet in memory) | 5191 ms |
| 2–5 (app stopped, files still in memory) | 1540, 1750, 1427, 1638 ms (average 1589 ms) |

- The 5.2 s first start includes reading the APK from disk on a cold emulator.
- On a mid-range phone, expect the first start to be closer to the 1.4–1.8 s runs. Not measured.

## Memory

Command: `dumpsys meminfo`, about 20 s after start, map open on the default view, no Map Intelligence layers.

| Part | Size |
|---|---|
| Total PSS | 187.5 MB |
| Total RSS | 289.4 MB |
| Native heap (Flutter engine, MapLibre, tile cache) | 103.3 MB |
| Java heap | 4.5 MB |
| Code | 42.8 MB |
| Graphics | 0 (the emulator draws on the PC's GPU, so phone graphics memory is not seen here) |

This is in the usual range for a Flutter + MapLibre map app.
Memory after a long session is not measured: an 8-hour tracking run needs a phone.

## Network while idle

Bytes on the emulator's network interfaces over 120 s. These counts are for the whole device: Google services are included.

| Situation | Bytes in 120 s |
|---|---|
| App open on the map, untouched | 44.5 KB (includes the last map tiles and the online check every 30 s) |
| App in the background (Home pressed) | 16.3 KB (Android itself; the app's 30 s check stops, T5) |

The background drop matches T5, which stops the online check when the app is hidden. Exact per-app counts need Android Studio's Network Inspector or a phone.

## Heavier jobs

Measured earlier in Phase 02:

| Job | Result | Where |
|---|---|---|
| Print an A3 map to GeoPDF | about 5 s from tap to file | Emulator, release build |
| Photo with stamp, 2560×1920 JPEG | about 1.0 s encode, about 2.5 MB file | PC benchmark. No faster path without a native library; left as is. |
| Live Map Intelligence fetch | FIRMS 6 s; CHIRPS 3.5–8 s (~3 MB); government probes 0.1–1.2 s | PC, home connection (see `map_intelligence_status.md`) |

## Large real WMP project (Phase 02, Task E1)

Package: the owner's Builder export, 32.3 MB, with a 54.5 MB GeoPackage, 7 layers and 2,033 features. The file is local and never committed. Device: same emulator, version 0.16.1.

| Measure | Result |
|---|---|
| Memory, map open without a project (two government layers on) | 240 MB PSS |
| Open the project from the Library until the map stops loading (includes the government layer checks) | about 9 s (timed by polling the screen, so ±1–2 s) |
| Memory with the project open, whole area visible | 274 MB PSS (+34 MB) |
| Memory after zooming in to about z15 (map tile cache grows) | 364 MB PSS |
| Open the same project again 3 times | 358 → 358 → 357 MB: **no growth per open**, so no leak seen |
| Import on the PC (unzip, checks, display copy) | 8.9 s in total |

Where the PC import time goes (stage timer):

| Stage | Time |
|---|---|
| Unzip the GeoPackage | 1.1 s |
| SK_Kawasan_397: display copy and simplification | 3.9 s |
| Aresta_Inti | 2.7 s |
| Aresta_Plasma | 1.1 s |
| Other 4 layers | < 0.1 s |

What this means:
- The heavy part is the one-time display copy of large polygon layers during import, and the user sees a progress bar.
- Opening an already imported project does not repeat it.
- A phone CPU is slower than the PC, so the import may take several times longer. That is not measured.
- **No code change was made:** the brief allows optimisation only with measured evidence, and the phone number is still missing. If a phone import of this package takes over about 30 s, the first target is the display-copy step for large polygon layers.

**Requires physical device verification:** import time and memory of this package on a 3–4 GB RAM phone (checklist item 10.1).

## APK size

Release 0.16.0, split per ABI:

| APK | Size |
|---|---|
| arm64-v8a (phones) | 38.8 MB |
| x86_64 | 40.6 MB |

No new dependencies were added in Phase 02.

## Requires physical device verification

- Battery drain during an 8-hour track, screen off (T5 should reduce it).
- Start-up and memory on a low-end phone (2–3 GB RAM).
- Print time on a phone GPU. `takeSnapshot` has a 120 s limit.
- Camera capture and stamp time on a phone.
- GPS accuracy and how often the position updates.
