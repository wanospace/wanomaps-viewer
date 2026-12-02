/// Douglas–Peucker simplification for display copies of very large geometries (audit C1).
/// Coordinates are lon/lat degrees; tolerance in degrees (1e-5° ≈ 1.1 m at the equator). Pure Dart.
library;

import 'gpkg_geometry.dart';

List<List<double>> simplifyLine(List<List<double>> pts, double tol, {bool ring = false}) {
  final minPoints = ring ? 4 : 2;
  if (pts.length <= minPoints || tol <= 0) return pts;
  final keep = List<bool>.filled(pts.length, false);
  keep[0] = keep[pts.length - 1] = true;
  final stack = <(int, int)>[(0, pts.length - 1)];
  final tol2 = tol * tol;
  while (stack.isNotEmpty) {
    final (a, b) = stack.removeLast();
    var maxD = 0.0;
    var idx = -1;
    for (var i = a + 1; i < b; i++) {
      final d = _segDist2(pts[i], pts[a], pts[b]);
      if (d > maxD) {
        maxD = d;
        idx = i;
      }
    }
    if (idx >= 0 && maxD > tol2) {
      keep[idx] = true;
      stack
        ..add((a, idx))
        ..add((idx, b));
    }
  }
  final out = [for (var i = 0; i < pts.length; i++) if (keep[i]) pts[i]];
  if (ring && out.length < 4) return pts; // never collapse a ring
  return out;
}

double _segDist2(List<double> p, List<double> a, List<double> b) {
  final dx = b[0] - a[0], dy = b[1] - a[1];
  if (dx == 0 && dy == 0) {
    final ex = p[0] - a[0], ey = p[1] - a[1];
    return ex * ex + ey * ey;
  }
  var t = ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / (dx * dx + dy * dy);
  t = t.clamp(0.0, 1.0);
  final ex = p[0] - (a[0] + t * dx), ey = p[1] - (a[1] + t * dy);
  return ex * ex + ey * ey;
}

/// Simplified copy of a GeoJSON-like geometry (points untouched).
GpkgGeometry simplifyGeometry(GpkgGeometry g, double tol) {
  List<List<double>> line(Object? c) => simplifyLine((c as List).cast<List<double>>(), tol);
  List<List<List<double>>> poly(Object? c) =>
      [for (final r in (c as List)) simplifyLine((r as List).cast<List<double>>(), tol, ring: true)];
  return switch (g.type) {
    'LineString' => GpkgGeometry(g.type, line(g.coordinates), srsId: g.srsId),
    'MultiLineString' => GpkgGeometry(g.type, [for (final l in g.coordinates as List) line(l)], srsId: g.srsId),
    'Polygon' => GpkgGeometry(g.type, poly(g.coordinates), srsId: g.srsId),
    'MultiPolygon' => GpkgGeometry(g.type, [for (final pl in g.coordinates as List) poly(pl)], srsId: g.srsId),
    _ => g,
  };
}
