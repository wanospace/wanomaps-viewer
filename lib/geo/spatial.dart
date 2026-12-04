/// Planar tests on `[lon, lat]` coordinates (GeoJSON order). Inside/outside does not depend on the
/// projection for field-sized polygons, so no reprojection is needed here; measurements of size
/// live in geodesy.dart.
library;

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
