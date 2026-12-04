/// Planar tests on `[lon, lat]` coordinates (GeoJSON order). Inside/outside does not depend on the
/// projection for field-sized polygons, so no reprojection is needed here; measurements of size
/// live in geodesy.dart.
library;

import 'dart:math' as math;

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
