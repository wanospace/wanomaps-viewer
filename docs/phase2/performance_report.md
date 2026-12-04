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
