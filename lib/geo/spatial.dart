/// Planar tests on `[lon, lat]` coordinates (GeoJSON order). Inside/outside does not depend on the
/// projection for field-sized polygons, so no reprojection is needed here; measurements of size
/// live in geodesy.dart.
library;

import 'dart:math' as math;

import 'geodesy.dart' show equalAreaXY;

/// Even–odd ray test against one ring (closed or not).
bool _inRing(double x, double y, List ring) {
  var inside = false;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final xi = (ring[i][0] as num).toDouble(), yi = (ring[i][1] as num).toDouble();
    final xj = (ring[j][0] as num).toDouble(), yj = (ring[j][1] as num).toDouble();
    if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) inside = !inside;
  }
  return inside;
}

/// True when [p] lies inside a GeoJSON Polygon or MultiPolygon: inside an outer ring and not in
/// one of its holes. False for other geometry types.
bool pointInPolygon(List<double> p, String type, Object? coordinates) {
  final polygons = switch (type) {
    'Polygon' => [coordinates as List],
    'MultiPolygon' => [for (final poly in coordinates as List) poly as List],
    _ => const <List>[],
  };
  for (final poly in polygons) {
    if (poly.isEmpty || !_inRing(p[0], p[1], poly.first as List)) continue;
    if (!poly.skip(1).any((hole) => _inRing(p[0], p[1], hole as List))) return true;
  }
  return false;
}

/// "3 · Pump A, Gate, Well 2" for the names of features found inside a polygon; "0" when none.
String summarizeInside(List<String> names, {int show = 10}) => names.isEmpty
    ? '0'
    : '${names.length} · ${names.take(show).join(', ')}${names.length > show ? ', …' : ''}';

double _x(List p) => (p[0] as num).toDouble();
double _y(List p) => (p[1] as num).toDouble();
double _cross(List o, List a, List b) => (_x(a) - _x(o)) * (_y(b) - _y(o)) - (_y(a) - _y(o)) * (_x(b) - _x(o));

bool _onSegment(List p, List a, List b) =>
    _x(p) >= math.min(_x(a), _x(b)) && _x(p) <= math.max(_x(a), _x(b)) &&
    _y(p) >= math.min(_y(a), _y(b)) && _y(p) <= math.max(_y(a), _y(b));

/// Segments ab and cd cross or touch.
bool _segmentsMeet(List a, List b, List c, List d) {
  final d1 = _cross(c, d, a), d2 = _cross(c, d, b), d3 = _cross(a, b, c), d4 = _cross(a, b, d);
  if (((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))) return true;
  return (d1 == 0 && _onSegment(a, c, d)) || (d2 == 0 && _onSegment(b, c, d)) ||
      (d3 == 0 && _onSegment(c, a, b)) || (d4 == 0 && _onSegment(d, a, b));
}

/// Why the area of a Polygon / MultiPolygon may be wrong: 'Ring with fewer than 3 points' and/or
/// 'Edges cross' (a ring touches or crosses itself). Empty when no problem is found; holes that
/// cross their outer ring are not checked.
Set<String> geometryProblems(String type, Object? coordinates) {
  final polygons = switch (type) {
    'Polygon' => [coordinates as List],
    'MultiPolygon' => [for (final poly in coordinates as List) poly as List],
    _ => const <List>[],
  };
  final problems = <String>{};
  for (final poly in polygons) {
    for (final raw in poly) {
      final ring = <List>[];
      for (final p in raw as List) {
        if (ring.isEmpty || ring.last[0] != p[0] || ring.last[1] != p[1]) ring.add(p as List); // drop repeated points
      }
      if (ring.length > 1 && ring.first[0] == ring.last[0] && ring.first[1] == ring.last[1]) ring.removeLast();
      final n = ring.length;
      if (n < 3) {
        problems.add('Ring with fewer than 3 points');
        continue;
      }
      if (_crosses(ring)) problems.add('Edges cross');
    }
  }
  return problems;
}

/// Any two non-adjacent edges of a ring meet. Edges are sorted by their west end and only edges
/// whose x-ranges overlap are compared, so a ring of 100 000 vertices takes milliseconds, not minutes.
bool _crosses(List<List> ring) {
  final n = ring.length;
  final minX = [for (var i = 0; i < n; i++) math.min(_x(ring[i]), _x(ring[(i + 1) % n]))];
  final maxX = [for (var i = 0; i < n; i++) math.max(_x(ring[i]), _x(ring[(i + 1) % n]))];
  final order = List.generate(n, (i) => i)..sort((a, b) => minX[a].compareTo(minX[b]));
  for (var oi = 0; oi < n; oi++) {
    final i = order[oi];
    for (var oj = oi + 1; oj < n && minX[order[oj]] <= maxX[i]; oj++) {
      final j = order[oj];
      final gap = (i - j).abs();
      if (gap == 1 || gap == n - 1) continue; // neighbours share a vertex
      if (_segmentsMeet(ring[i], ring[(i + 1) % n], ring[j], ring[(j + 1) % n])) return true;
    }
  }
  return false;
}

/// Area in m² of the part of polygon A that lies inside polygon B (Polygon or MultiPolygon, WGS 84
/// `[lon, lat]`). Null for other types or when the polygons are too big to compare here.
///
/// Green's theorem: the overlap's area is the shoelace sum over its boundary, which is made of the
/// pieces of A's edges inside B and of B's edges inside A. So no clipped polygon is built. Shared
/// edges count once, when both run the same way. Works in [equalAreaXY], so the result agrees with
/// [polygonMeasure]. Assumes valid polygons (see [geometryProblems]).
/// shortcut: compares every edge of A with every edge of B; returns null above 20 million pairs.
double? overlapArea(String typeA, Object? coordsA, String typeB, Object? coordsB) {
  final a = _projectedRings(typeA, coordsA), b = _projectedRings(typeB, coordsB);
  if (a == null || b == null) return null;
  if (a.isEmpty || b.isEmpty) return 0;
  // a local origin keeps the shoelace terms small, so rounding stays at the size of the polygons
  final ox = a[0][0][0], oy = a[0][0][1];
  for (final r in [...a, ...b]) {
    for (final p in r) {
      p[0] -= ox;
      p[1] -= oy;
    }
  }
  final na = a.fold<int>(0, (s, r) => s + r.length), nb = b.fold<int>(0, (s, r) => s + r.length);
  if (na * nb > 20000000) return null;
  return math.max(0, _insideSum(a, b, sameWayCounts: true) + _insideSum(b, a, sameWayCounts: false));
}

/// Rings in equal-area metres, outer rings counter-clockwise and holes clockwise, not closed.
List<List<List<double>>>? _projectedRings(String type, Object? coordinates) {
  final polygons = switch (type) {
    'Polygon' => [coordinates as List],
    'MultiPolygon' => [for (final poly in coordinates as List) poly as List],
    _ => null,
  };
  if (polygons == null) return null;
  final rings = <List<List<double>>>[];
  for (final poly in polygons) {
    for (var i = 0; i < poly.length; i++) {
      final r = [for (final p in poly[i] as List) equalAreaXY([_x(p as List), _y(p)])];
      if (r.length > 1 && r.first[0] == r.last[0] && r.first[1] == r.last[1]) r.removeLast();
      if (r.length < 3) continue;
      var twice = 0.0;
      for (var k = 0; k < r.length; k++) {
        final p = r[k], q = r[(k + 1) % r.length];
        twice += p[0] * q[1] - q[0] * p[1];
      }
      rings.add((twice > 0) == (i == 0) ? r : r.reversed.toList());
    }
  }
  return rings;
}

/// Shoelace sum over the pieces of [from]'s edges that lie inside [other]. A piece running along a
/// collinear edge of [other] counts only when [sameWayCounts] and both edges point the same way.
/// Every other piece is classified by an exact inside test, the same way in both passes, so the
/// counted pieces close into loops even where two layers share a boundary digitised twice.
double _insideSum(List<List<List<double>>> from, List<List<List<double>>> other, {required bool sameWayCounts}) {
  final edges = [
    for (final r in other)
      for (var k = 0; k < r.length; k++) (r[k], r[(k + 1) % r.length]),
  ];
  var sum = 0.0;
  for (final r in from) {
    for (var k = 0; k < r.length; k++) {
      final p = r[k], q = r[(k + 1) % r.length];
      final dx = q[0] - p[0], dy = q[1] - p[1];
      final len2 = dx * dx + dy * dy;
      if (len2 == 0) continue;
      final len = math.sqrt(len2);
      final ts = <double>[0, 1];
      final along = <(double, double, bool)>[]; // collinear stretches: t range, same direction
      for (final (c, d) in edges) {
        if (math.max(c[0], d[0]) < math.min(p[0], q[0]) || math.min(c[0], d[0]) > math.max(p[0], q[0]) ||
            math.max(c[1], d[1]) < math.min(p[1], q[1]) || math.min(c[1], d[1]) > math.max(p[1], q[1])) {
          continue;
        }
        final ex = d[0] - c[0], ey = d[1] - c[1];
        final elen = math.sqrt(ex * ex + ey * ey);
        if (elen == 0) continue;
        final den = dx * ey - dy * ex;
        if (den.abs() > 1e-12 * len * elen) {
          final t = ((c[0] - p[0]) * ey - (c[1] - p[1]) * ex) / den;
          final u = ((c[0] - p[0]) * dy - (c[1] - p[1]) * dx) / den;
          if (t > 0 && t < 1 && u >= 0 && u <= 1) ts.add(t);
        } else if ((dx * (c[1] - p[1]) - dy * (c[0] - p[0])).abs() / len < 1e-6) {
          // on the same line: split at the other's ends and remember the shared stretch
          final tc = ((c[0] - p[0]) * dx + (c[1] - p[1]) * dy) / len2, td = ((d[0] - p[0]) * dx + (d[1] - p[1]) * dy) / len2;
          for (final t in [tc, td]) {
            if (t > 0 && t < 1) ts.add(t);
          }
          along.add((math.min(tc, td), math.max(tc, td), ex * dx + ey * dy > 0));
        }
      }
      ts.sort();
      for (var i = 1; i < ts.length; i++) {
        if (ts[i] - ts[i - 1] < 1e-12) continue;
        final tm = (ts[i - 1] + ts[i]) / 2;
        final on = along.where((a) => a.$1 < tm && tm < a.$2).firstOrNull;
        final counts = on == null
            ? other.where((ring) => _inRing(p[0] + dx * tm, p[1] + dy * tm, ring)).length.isOdd
            : sameWayCounts && on.$3;
        if (counts) {
          final s0x = p[0] + dx * ts[i - 1], s0y = p[1] + dy * ts[i - 1], s1x = p[0] + dx * ts[i], s1y = p[1] + dy * ts[i];
          sum += (s0x * s1y - s1x * s0y) / 2;
        }
      }
    }
  }
  return sum;
}
