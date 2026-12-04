# WanoMaps — performance assessment (Phase 03)

The timings below were measured on the development PC with Dart tests in JIT mode, on the owner's real package. A phone in release (AOT) mode runs the same code, typically 2–4 times slower than this PC. **Phone timings were not measured.**

## New computations

| Work | Where it runs | Measured | Expected load |
|---|---|---|---|
| Area and perimeter of a tapped polygon (P1) | UI thread, once per sheet | under 1 ms for field blocks | one feature per tap |
| Markers inside (P2) | UI thread | ray test per marker; under 1 ms for hundreds of markers | the user's markers (tens to hundreds) |
| Geometry check (P3) | background isolate (`compute`) | all 1,870 real polygons: 2.1 s in total; the largest (597,021 vertices): **0.84 s** | the features under one tap |
| Overlap (P4) | same isolate | 300 real pairs: 1.4 s in total; slowest pair 67 ms | pairs among the 2–3 features under one tap |
| Opacity change (P7) | platform call per map layer | one `setLayerProperties` per style layer (1–4 per WMP layer or file) | per slider step |
| Reorder of imported files (P7) | map rebuild when the panel closes | same cost as opening a file (style rebuilt, sources reloaded) | rare |

## Decisions taken for speed

- **The geometry check went from O(n²) to a sort-by-x sweep** after the first version took 37 s on the real package.
- **Identify computes off the UI thread.** `compute` sends only the geometries; this also avoids the risk of a closure capturing widgets.
- **`overlapArea` refuses work above 20 million edge pairs** and shows nothing rather than freezing (`shortcut:` comment in the code). A sweep like the one in P3 can lift this limit in Phase 04 if very large polygons need overlaps.
- **Opacity is applied live, not by rebuilding the style.** Only the reorder rebuilds, because MapLibre cannot move layers.

## Unchanged from Phase 02

Large-package figures (open 9 s, +34 MB, no leak over 3 reopenings) are in `docs/phase2/performance_report.md`. Phase 03 adds no work when a package opens.

## Open

- Measure identify on the 597,021-vertex feature on a real mid-range phone. On the x86_64 emulator the sheet took several seconds to open (not timed precisely).
