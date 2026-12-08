import 'dart:math' as math;

/// Result of [polygonFromPoints]: the outline (lon/lat, not closed) and the indexes of the input
/// points left out as outliers.
typedef PointsPolygon = ({List<List<double>> ring, List<int> excluded});

/// Polygon from field points (lon/lat), e.g. the corners of a block checked on foot.
///
/// Outlier rule: a point is left out when its distance to the median centre is more than [k] times
/// the median distance of all points. A stray point checked elsewhere that day is dropped, while the
/// corners of the area itself are all about the same distance from the centre and stay in.
/// [byTime] keeps the points in the order given (the order they were captured, for walked
/// boundaries with inward corners); otherwise the outline is the convex hull (no inward corners).
/// Returns null when fewer than 3 points remain.
PointsPolygon? polygonFromPoints(List<List<double>> lonLat, {double k = 3, bool byTime = false}) {
  if (lonLat.length < 3) return null;
  double median(List<double> v) {
    final s = [...v]..sort();
    final m = s.length ~/ 2;
    return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
  }

  // local metres around the median centre: fine for the size of a field area
  final cLon = median([for (final p in lonLat) p[0]]), cLat = median([for (final p in lonLat) p[1]]);
  final kx = 111320 * math.cos(cLat * math.pi / 180);
  final xy = [for (final p in lonLat) [(p[0] - cLon) * kx, (p[1] - cLat) * 110540]];
  final d = [for (final p in xy) math.sqrt(p[0] * p[0] + p[1] * p[1])];
  final limit = median(d) * k;
  final excluded = [for (var i = 0; i < d.length; i++) if (limit > 0 && d[i] > limit) i];
  final kept = [for (var i = 0; i < lonLat.length; i++) if (!excluded.contains(i)) i];
  if (kept.length < 3) return null;
  final order = byTime ? kept : _hull(kept, xy);
  if (order.length < 3) return null; // all points on one line
  return (ring: [for (final i in order) [...lonLat[i]]], excluded: excluded);
}

/// Convex hull (Andrew's monotone chain) of the points [idx] in [xy]; counter-clockwise indexes.
List<int> _hull(List<int> idx, List<List<double>> xy) {
  final pts = [...idx]..sort((a, b) => xy[a][0] != xy[b][0] ? xy[a][0].compareTo(xy[b][0]) : xy[a][1].compareTo(xy[b][1]));
  double cross(int o, int a, int b) =>
      (xy[a][0] - xy[o][0]) * (xy[b][1] - xy[o][1]) - (xy[a][1] - xy[o][1]) * (xy[b][0] - xy[o][0]);
  List<int> chain(Iterable<int> seq) {
    final h = <int>[];
    for (final p in seq) {
      while (h.length >= 2 && cross(h[h.length - 2], h.last, p) <= 0) {
        h.removeLast();
      }
      h.add(p);
    }
    return h..removeLast();
  }

  return [...chain(pts), ...chain(pts.reversed)];
}
