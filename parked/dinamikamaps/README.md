# Parked for DinamikaMaps

Code that works but belongs to DinamikaMaps (`.dmp`, the client product with a plantation base dataset),
not to WanoMaps (the generic, experimental parent app). It is kept out of `lib/` and out of the build.

- `proximity/` — "Hotspots near my blocks" (built in the WanoMaps 0.6.0 draft): FIRMS detections counted
  per block inside or within 0.5 / 1 / 2 / 5 km, nearest block per detection, fly to block. Needs a known
  block layer (BLOK / AFDELING), which DinamikaMaps will ship as its base dataset.
  Files: `proximity.dart` (pure Dart geometry + report), `proximity_controller.dart` (Riverpod state),
  `proximity_sheet.dart` (UI card), `proximity_test.dart` (unit tests).
