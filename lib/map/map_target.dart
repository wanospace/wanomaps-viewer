import 'package:flutter_riverpod/legacy.dart';

/// A place the map should show next (search result, saved track, marker…), with an optional
/// geometry to highlight. Consumed and cleared by the live map.
class MapTarget {
  const MapTarget({required this.bounds, this.highlight, this.zoom});
  final List<double> bounds; // [west, south, east, north]
  final Map<String, Object?>? highlight; // GeoJSON geometry
  final double? zoom; // for points

  factory MapTarget.point(double lon, double lat, {double zoom = 16, Map<String, Object?>? highlight}) =>
      MapTarget(bounds: [lon, lat, lon, lat], zoom: zoom, highlight: highlight ?? {'type': 'Point', 'coordinates': [lon, lat]});

  factory MapTarget.geometry(Map<String, Object?> geometry) {
    final b = geometryBounds(geometry);
    return MapTarget(bounds: b ?? const [0, 0, 0, 0], highlight: geometry, zoom: 16);
  }
}

final mapTargetProvider = StateProvider<MapTarget?>((ref) => null);

/// [west, south, east, north] of any GeoJSON geometry, or null when it has no coordinates.
List<double>? geometryBounds(Map<String, Object?>? g) {
  if (g == null) return null;
  var w = double.infinity, s = double.infinity, e = -double.infinity, n = -double.infinity;
  void walk(Object? c) {
    if (c is List && c.length >= 2 && c[0] is num && c[1] is num) {
      final x = (c[0] as num).toDouble(), y = (c[1] as num).toDouble();
      if (x < w) w = x;
      if (x > e) e = x;
      if (y < s) s = y;
      if (y > n) n = y;
    } else if (c is List) {
      for (final x in c) {
        walk(x);
      }
    }
  }

  if (g['type'] == 'GeometryCollection') {
    for (final x in (g['geometries'] as List? ?? const [])) {
      final b = geometryBounds((x as Map).cast<String, Object?>());
      if (b != null) walk([[b[0], b[1]], [b[2], b[3]]]);
    }
  } else {
    walk(g['coordinates']);
  }
  return w.isFinite ? [w, s, e, n] : null;
}
