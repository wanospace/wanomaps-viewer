/// Environmental statistics for the intelligence screens and the area report. Pure Dart (no Flutter),
/// deterministic, so every number can be reproduced from the same inputs and tested.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../geo/spatial.dart' show pointInPolygon;
import 'dataset.dart';

// ------------------------------------------------------------------ fire

/// Detections per local calendar day, oldest first, for the days the window touches.
/// Days with no detection are present with 0: the data arrived and had nothing for that day.
List<({DateTime day, int count})> dailyCounts(List<Map<String, Object?>> features, Duration window, DateTime now) {
  final end = DateTime(now.year, now.month, now.day);
  final startT = now.subtract(window);
  final start = DateTime(startT.year, startT.month, startT.day);
  final days = <DateTime>[];
  for (var d = start; !d.isAfter(end); d = DateTime(d.year, d.month, d.day + 1)) {
    days.add(d);
  }
  final counts = List<int>.filled(days.length, 0);
  for (final f in features) {
    final ms = (f['properties'] as Map?)?['ms'];
    if (ms is! int) continue;
    final t = DateTime.fromMillisecondsSinceEpoch(ms); // local time
    final i = days.indexWhere((d) => d.year == t.year && d.month == t.month && d.day == t.day);
    if (i >= 0) counts[i]++;
  }
  return [for (var i = 0; i < days.length; i++) (day: days[i], count: counts[i])];
}

/// Detections by normalised confidence ('low', 'nominal', 'high').
Map<String, int> confidenceCounts(List<Map<String, Object?>> features) {
  final out = <String, int>{};
  for (final f in features) {
    final c = '${(f['properties'] as Map?)?['conf'] ?? ''}';
    out[c] = (out[c] ?? 0) + 1;
  }
  return out;
}


const _wgsA = 6378137.0, _wgsE2 = 0.00669437999014; // WGS 84 semi-major axis, first eccentricity²

/// Metres per degree of longitude and of latitude at [lat] on the WGS 84 ellipsoid.
(double, double) _metresPerDegree(double lat) {
  final s = math.sin(lat * math.pi / 180), w = 1 - _wgsE2 * s * s;
  final n = _wgsA / math.sqrt(w), m = _wgsA * (1 - _wgsE2) / (w * math.sqrt(w)); // prime vertical, meridian radii
  return (n * math.cos(lat * math.pi / 180) * math.pi / 180, m * math.pi / 180);
}

List<List> _rings(String type, Object? coords) => switch (type) {
      'Polygon' => [for (final r in coords as List) r as List],
      'MultiPolygon' => [for (final poly in coords as List) for (final r in poly as List) r as List],
      _ => const [],
    };

/// Bounding box [west, south, east, north] of a polygon, or null.
List<double>? polygonBounds(String type, Object? coords) {
  var w = double.infinity, s = double.infinity, e = -double.infinity, n = -double.infinity;
  for (final r in _rings(type, coords)) {
    for (final p in r) {
      final x = ((p as List)[0] as num).toDouble(), y = (p[1] as num).toDouble();
      w = math.min(w, x);
      e = math.max(e, x);
      s = math.min(s, y);
      n = math.max(n, y);
    }
  }
  return w.isFinite ? [w, s, e, n] : null;
}

/// Distance in metres from [p] to the polygon: 0 inside, else to the nearest edge.
double distanceToPolygon(List<double> p, String type, Object? coords) => _distance(p, _pack(type, coords));

/// Rings as flat [x0, y0, x1, y1, …] arrays: the loops below run over plain doubles instead of
/// casting nested lists (40× faster on a 600 000-vertex permit).
List<Float64List> _pack(String type, Object? coords) => [
      for (final r in _rings(type, coords))
        Float64List.fromList([for (final q in r) for (final v in (q as List).take(2)) (v as num).toDouble()]),
    ];

/// Even–odd ray test over all rings: inside an outer ring and not in a hole (valid polygons).
bool _inside(double x, double y, List<Float64List> rings) {
  var inside = false;
  for (final r in rings) {
    final n = r.length ~/ 2;
    for (var i = 0, j = n - 1; i < n; j = i++) {
      final yi = r[2 * i + 1], yj = r[2 * j + 1];
      if ((yi > y) != (yj > y)) {
        final xi = r[2 * i], xj = r[2 * j];
        if (x < (xj - xi) * (y - yi) / (yj - yi) + xi) inside = !inside;
      }
    }
  }
  return inside;
}

double _distance(List<double> p, List<Float64List> rings) {
  if (_inside(p[0], p[1], rings)) return 0;
  final (k, m) = _metresPerDegree(p[1]);
  var best2 = double.infinity;
  for (final r in rings) {
    final n = r.length ~/ 2;
    for (var i = 0, j = n - 1; i < n; j = i++) {
      final ax = (r[2 * j] - p[0]) * k, ay = (r[2 * j + 1] - p[1]) * m;
      final dx = (r[2 * i] - p[0]) * k - ax, dy = (r[2 * i + 1] - p[1]) * m - ay;
      final len2 = dx * dx + dy * dy;
      final t = len2 == 0 ? 0.0 : (-(ax * dx + ay * dy) / len2).clamp(0.0, 1.0);
      final x = ax + t * dx, y = ay + t * dy;
      final d2 = x * x + y * y;
      if (d2 < best2) best2 = d2;
    }
  }
  return math.sqrt(best2);
}

class FireExposure {
  const FireExposure({required this.inside, required this.within1km, required this.within5km, this.nearestM, this.distancesSkipped = false});
  final int inside, within1km, within5km; // cumulative: within1km includes inside
  final double? nearestM; // null when no detection within the search box (or distances skipped)
  final bool distancesSkipped;
}

/// Detections inside a polygon and within 1 km and 5 km of it.
/// shortcut: distances are skipped above 50 million point × edge pairs (only "inside" is counted);
/// a spatial index would lift this for very large permits.
FireExposure fireExposure(String type, Object? coords, List<Map<String, Object?>> features) {
  final b = polygonBounds(type, coords);
  if (b == null) return const FireExposure(inside: 0, within1km: 0, within5km: 0);
  // 5 km box around the polygon; points outside it cannot count
  // 1 % margin: the metres per degree change slightly across a tall polygon
  final (k, m) = _metresPerDegree(math.max(b[1].abs(), b[3].abs()));
  final padLat = 5050 / m, padLon = 5050 / k;
  final near = <List<double>>[];
  for (final f in features) {
    final pr = f['properties'] as Map?;
    final lon = (pr?['lon'] as num?)?.toDouble(), lat = (pr?['lat'] as num?)?.toDouble();
    if (lon == null || lat == null) continue;
    if (lon < b[0] - padLon || lon > b[2] + padLon || lat < b[1] - padLat || lat > b[3] + padLat) continue;
    near.add([lon, lat]);
  }
  final rings = _pack(type, coords);
  final edges = rings.fold<int>(0, (n, r) => n + r.length ~/ 2);
  final skip = near.length * edges > 50000000;
  var inside = 0, w1 = 0, w5 = 0;
  double? nearest;
  for (final p in near) {
    final d = skip ? (_inside(p[0], p[1], rings) ? 0.0 : double.infinity) : _distance(p, rings);
    if (d == 0) inside++;
    if (d <= 1000) w1++;
    if (d <= 5000) w5++;
    if (d.isFinite && (nearest == null || d < nearest)) nearest = d;
  }
  return FireExposure(inside: inside, within1km: w1, within5km: w5, nearestM: nearest, distancesSkipped: skip);
}

// ------------------------------------------------------------------ rainfall grid

class GridStats {
  const GridStats({required this.cells, required this.mean, required this.min, required this.max, this.normalMean, this.atCentreOnly = false});
  final int cells;
  final double mean, min, max;
  final double? normalMean; // mean of the long-term normal over the same cells
  final bool atCentreOnly; // polygon smaller than one cell: value of the cell under its centre

  double? get percentOfNormal => normalMean == null || normalMean! <= 0 ? null : mean / normalMean! * 100;
}

/// Statistics of the grid cells whose centre lies inside the polygon (unweighted mean: CHIRPS
/// cells differ in area by under 0.2 % across Kalimantan). A polygon too small to contain a cell
/// centre gets the cell under the centre of its bounding box. Null when the grid has no value there.
GridStats? gridStats(String type, Object? coords, RasterGrid g) {
  final b = polygonBounds(type, coords);
  if (b == null) return null;
  final c0 = math.max(0, ((b[0] - g.west) / g.cell).floor()), c1 = math.min(g.width - 1, ((b[2] - g.west) / g.cell).floor());
  final r0 = math.max(0, ((g.north - b[3]) / g.cell).floor()), r1 = math.min(g.height - 1, ((g.north - b[1]) / g.cell).floor());
  var n = 0, nn = 0;
  var sum = 0.0, nsum = 0.0, lo = double.infinity, hi = -double.infinity;
  for (var r = r0; r <= r1; r++) {
    for (var c = c0; c <= c1; c++) {
      final lon = g.west + (c + 0.5) * g.cell, lat = g.north - (r + 0.5) * g.cell;
      if (!pointInPolygon([lon, lat], type, coords)) continue;
      final v = g.values[r * g.width + c];
      if (v.isNaN) continue;
      n++;
      sum += v;
      lo = math.min(lo, v);
      hi = math.max(hi, v);
      final nv = g.normal?[r * g.width + c];
      if (nv != null && !nv.isNaN) {
        nn++;
        nsum += nv;
      }
    }
  }
  if (n > 0) return GridStats(cells: n, mean: sum / n, min: lo, max: hi, normalMean: nn == n ? nsum / nn : null);
  final cx = (b[0] + b[2]) / 2, cy = (b[1] + b[3]) / 2;
  final v = g.valueAt(cx, cy);
  if (v == null) return null;
  return GridStats(cells: 1, mean: v, min: v, max: v, normalMean: g.normalAt(cx, cy), atCentreOnly: true);
}

// ------------------------------------------------------------------ terrain

/// Up to [max] sample points on a regular grid inside the polygon (at least the bbox centre or a
/// vertex, so small polygons still get one sample).
/// shortcut: a sample grid, not every DEM cell; enough for a range and a mean over a block.
List<List<double>> samplePoints(String type, Object? coords, {int max = 64}) {
  final b = polygonBounds(type, coords);
  if (b == null) return const [];
  final out = <List<double>>[];
  for (var n = math.sqrt(max).floor(); n >= 1 && out.isEmpty; n = n ~/ 2) {
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < n; j++) {
        final p = [b[0] + (i + 0.5) / n * (b[2] - b[0]), b[1] + (j + 0.5) / n * (b[3] - b[1])];
        if (pointInPolygon(p, type, coords)) out.add(p);
      }
    }
    if (n == 1) break;
  }
  if (out.isEmpty) {
    final first = _rings(type, coords).first.first as List;
    out.add([(first[0] as num).toDouble(), (first[1] as num).toDouble()]);
  }
  return out;
}

/// Slope in degrees from the height here and [d] metres to the east and to the north.
double slopeDegrees(double h, double hEast, double hNorth, double d) {
  final gx = (hEast - h) / d, gy = (hNorth - h) / d;
  return math.atan(math.sqrt(gx * gx + gy * gy)) * 180 / math.pi;
}

/// [lon, lat] moved [east] and [north] metres.
List<double> offsetMetres(List<double> p, double east, double north) {
  final (k, m) = _metresPerDegree(p[1]);
  return [p[0] + east / k, p[1] + north / m];
}

class TerrainStats {
  const TerrainStats({required this.samples, required this.min, required this.mean, required this.max, required this.meanSlope, required this.maxSlope});
  final int samples;
  final double min, mean, max, meanSlope, maxSlope;
}

/// Terrain statistics from sampled heights: (height, height east, height north) per sample point,
/// with [d] the offset in metres. Samples with a missing height are left out; null when none is left.
TerrainStats? terrainStats(List<(double?, double?, double?)> samples, double d) {
  final hs = <double>[], slopes = <double>[];
  for (final (h, e, n) in samples) {
    if (h == null) continue;
    hs.add(h);
    if (e != null && n != null) slopes.add(slopeDegrees(h, e, n, d));
  }
  if (hs.isEmpty) return null;
  double mean(List<double> v) => v.isEmpty ? double.nan : v.reduce((a, b) => a + b) / v.length;
  return TerrainStats(
    samples: hs.length,
    min: hs.reduce(math.min),
    mean: mean(hs),
    max: hs.reduce(math.max),
    meanSlope: mean(slopes),
    maxSlope: slopes.isEmpty ? double.nan : slopes.reduce(math.max),
  );
}
