/// Geodesic measurements on WGS 84. Pure Dart.
///
/// * Distances: Vincenty's inverse formula on the WGS 84 ellipsoid (mm accuracy; falls back to
///   the great circle on the authalic sphere for the rare nearly-antipodal non-convergence).
/// * Areas: equal-area mapping of the WGS 84 ellipsoid onto the authalic sphere (radius
///   6 371 007.2 m) through the authalic latitude, then spherical excess. Matches ellipsoidal
///   areas (QGIS) to about 0.01 % for field-sized polygons. Using the plain latitude instead
///   overstates areas near the equator by about 0.45 %.
/// Coordinates are `[lon, lat]` in degrees, like GeoJSON.
library;

import 'dart:math' as math;

import 'utm.dart';

const _a = 6378137.0;
const _f = 1 / 298.257223563;
const _b = _a * (1 - _f);
const kAuthalicRadius = 6371007.2;

double _rad(double d) => d * math.pi / 180;
double _deg(double r) => r * 180 / math.pi;

/// Ellipsoidal distance in metres between two `[lon, lat]` points.
double distance(List<double> p1, List<double> p2) {
  final l = _rad(p2[0] - p1[0]);
  final u1 = math.atan((1 - _f) * math.tan(_rad(p1[1])));
  final u2 = math.atan((1 - _f) * math.tan(_rad(p2[1])));
  final sinU1 = math.sin(u1), cosU1 = math.cos(u1), sinU2 = math.sin(u2), cosU2 = math.cos(u2);
  var lambda = l;
  for (var i = 0; i < 200; i++) {
    final sinL = math.sin(lambda), cosL = math.cos(lambda);
    final sinSigma = math.sqrt(math.pow(cosU2 * sinL, 2) + math.pow(cosU1 * sinU2 - sinU1 * cosU2 * cosL, 2));
    if (sinSigma == 0) return 0; // coincident points
    final cosSigma = sinU1 * sinU2 + cosU1 * cosU2 * cosL;
    final sigma = math.atan2(sinSigma, cosSigma);
    final sinAlpha = cosU1 * cosU2 * sinL / sinSigma;
    final cos2Alpha = 1 - sinAlpha * sinAlpha;
    final cos2SigmaM = cos2Alpha == 0 ? 0.0 : cosSigma - 2 * sinU1 * sinU2 / cos2Alpha; // equatorial line
    final c = _f / 16 * cos2Alpha * (4 + _f * (4 - 3 * cos2Alpha));
    final prev = lambda;
    lambda = l + (1 - c) * _f * sinAlpha * (sigma + c * sinSigma * (cos2SigmaM + c * cosSigma * (-1 + 2 * cos2SigmaM * cos2SigmaM)));
    if ((lambda - prev).abs() < 1e-12) {
      final uSq = cos2Alpha * (_a * _a - _b * _b) / (_b * _b);
      final aa = 1 + uSq / 16384 * (4096 + uSq * (-768 + uSq * (320 - 175 * uSq)));
      final bb = uSq / 1024 * (256 + uSq * (-128 + uSq * (74 - 47 * uSq)));
      final dSigma = bb *
          sinSigma *
          (cos2SigmaM +
              bb / 4 *
                  (cosSigma * (-1 + 2 * cos2SigmaM * cos2SigmaM) -
                      bb / 6 * cos2SigmaM * (-3 + 4 * sinSigma * sinSigma) * (-3 + 4 * cos2SigmaM * cos2SigmaM)));
      return _b * aa * (sigma - dSigma);
    }
  }
  return _haversine(p1, p2);
}

double _haversine(List<double> p1, List<double> p2) {
  final dLat = _rad(p2[1] - p1[1]), dLon = _rad(p2[0] - p1[0]);
  final h = math.pow(math.sin(dLat / 2), 2) + math.cos(_rad(p1[1])) * math.cos(_rad(p2[1])) * math.pow(math.sin(dLon / 2), 2);
  return 2 * kAuthalicRadius * math.asin(math.min(1, math.sqrt(h)));
}

/// Length of a polyline in metres.
double lineLength(List<List<double>> pts) {
  var s = 0.0;
  for (var i = 1; i < pts.length; i++) {
    s += distance(pts[i - 1], pts[i]);
  }
  return s;
}

/// Perimeter of a ring (closed automatically).
double perimeter(List<List<double>> ring) =>
    ring.length < 2 ? 0 : lineLength(ring) + (_same(ring.first, ring.last) ? 0 : distance(ring.last, ring.first));

bool _same(List<double> a, List<double> b) => a[0] == b[0] && a[1] == b[1];

const _e2 = _f * (2 - _f);
final _e = math.sqrt(_e2);
double _q(double sinPhi) =>
    (1 - _e2) * (sinPhi / (1 - _e2 * sinPhi * sinPhi) - math.log((1 - _e * sinPhi) / (1 + _e * sinPhi)) / (2 * _e));
final _qPole = _q(1);

/// Sine of the authalic latitude for a geodetic latitude in degrees.
double _sinAuthalic(double lat) => _q(math.sin(_rad(lat))) / _qPole;

/// `[x, y]` in metres on the cylindrical equal-area projection of the authalic sphere: planar
/// areas there are ellipsoidal areas. [ringArea] is the shoelace formula in this projection.
List<double> equalAreaXY(List<double> lonLat) =>
    [kAuthalicRadius * _rad(lonLat[0]), kAuthalicRadius * _sinAuthalic(lonLat[1])];

/// Area of a ring in m² (absolute value; ring closed automatically).
double ringArea(List<List<double>> ring) {
  final pts = [...ring];
  if (pts.length > 1 && _same(pts.first, pts.last)) pts.removeLast();
  if (pts.length < 3) return 0;
  var total = 0.0;
  for (var i = 0; i < pts.length; i++) {
    final p1 = pts[i], p2 = pts[(i + 1) % pts.length];
    total += _rad(p2[0] - p1[0]) * (2 + _sinAuthalic(p1[1]) + _sinAuthalic(p2[1]));
  }
  return (total * kAuthalicRadius * kAuthalicRadius / 2).abs();
}

/// Area in m² (holes subtracted) and perimeter in metres (every ring, as QGIS counts it) of a
/// GeoJSON Polygon or MultiPolygon in WGS 84 `[lon, lat]`. Null for other types.
({double area, double perimeter})? polygonMeasure(String type, Object? coordinates) {
  List<List<double>> ring(Object? r) => [for (final p in r as List) [(p as List)[0].toDouble(), p[1].toDouble()]];
  final polygons = switch (type) {
    'Polygon' => [coordinates as List],
    'MultiPolygon' => [for (final poly in coordinates as List) poly as List],
    _ => null,
  };
  if (polygons == null) return null;
  var area = 0.0, length = 0.0;
  for (final poly in polygons) {
    for (var i = 0; i < poly.length; i++) {
      final r = ring(poly[i]);
      area += i == 0 ? ringArea(r) : -ringArea(r); // ring 0 is the outer boundary, the rest are holes
      length += perimeter(r);
    }
  }
  return (area: math.max(0, area), perimeter: length);
}

/// Initial bearing in degrees (0 = north, clockwise) from p1 to p2.
double bearing(List<double> p1, List<double> p2) {
  final la1 = _rad(p1[1]), la2 = _rad(p2[1]), dl = _rad(p2[0] - p1[0]);
  final y = math.sin(dl) * math.cos(la2);
  final x = math.cos(la1) * math.sin(la2) - math.sin(la1) * math.cos(la2) * math.cos(dl);
  return (_deg(math.atan2(y, x)) + 360) % 360;
}

/// Ground resolution of the map in metres per logical pixel (MapLibre uses 512-px tiles).
double metersPerPixel(double lat, double zoom) => 40075016.686 * math.cos(_rad(lat)) / (512 * math.pow(2, zoom));

String formatDistance(double m) {
  if (m < 1) return '${(m * 100).toStringAsFixed(0)} cm';
  if (m < 1000) return '${m.toStringAsFixed(m < 100 ? 1 : 0)} m';
  return '${(m / 1000).toStringAsFixed(m < 10000 ? 2 : 1)} km';
}

/// m², ha and km² — all three, the field usually wants hectares.
String formatArea(double m2) {
  final ha = m2 / 10000;
  if (m2 < 10000) return '${m2.toStringAsFixed(0)} m² · ${ha.toStringAsFixed(3)} ha';
  if (m2 < 1e7) return '${ha.toStringAsFixed(2)} ha · ${m2.toStringAsFixed(0)} m²';
  return '${(m2 / 1e6).toStringAsFixed(2)} km² · ${ha.toStringAsFixed(0)} ha';
}

String formatDuration(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  return h > 0 ? '${h}h ${m.toString().padLeft(2, '0')}m' : '${m}m ${s.toString().padLeft(2, '0')}s';
}

/// Decimal degrees or degrees-minutes-seconds.
String formatCoord(double v, bool lat, bool dms) {
  if (!dms) return v.toStringAsFixed(6);
  final h = lat ? (v >= 0 ? 'N' : 'S') : (v >= 0 ? 'E' : 'W');
  var a = v.abs();
  var d = a.floor();
  a = (a - d) * 60;
  var mnt = a.floor();
  var sec = double.parse(((a - mnt) * 60).toStringAsFixed(2));
  if (sec >= 60) {
    sec = 0;
    mnt++;
  }
  if (mnt >= 60) {
    mnt = 0;
    d++;
  }
  return '$d°${mnt.toString().padLeft(2, '0')}′${sec.toStringAsFixed(2).padLeft(5, '0')}″$h';
}

/// A position in the user's format: dd | dms | utm.
String formatPosition(double lon, double lat, String format) => format == 'utm'
    ? lonLatToUtm(lon, lat).format()
    : '${formatCoord(lat, true, format == 'dms')}, ${formatCoord(lon, false, format == 'dms')}';

/// Parse a typed coordinate: "-0.5, 117.1", "0.5 117.1", "0°30′N 117°06′E", "117.1 E 0.5 S".
/// UTM is accepted too: "50N 542624 82178" (see [parseUtm]).
/// Returns `[lon, lat]` or null. A pair of plain numbers is read as latitude, longitude.
List<double>? parseCoordinate(String input) {
  final utm = parseUtm(input);
  if (utm != null) return utm;
  final s = input.trim().toUpperCase().replaceAll('’', "'").replaceAll('′', "'").replaceAll('″', '"').replaceAll('”', '"');
  final plain = RegExp(r'^\s*(-?\d+(?:\.\d+)?)\s*[,;\s]\s*(-?\d+(?:\.\d+)?)\s*$').firstMatch(s);
  if (plain != null) {
    final lat = double.parse(plain.group(1)!), lon = double.parse(plain.group(2)!);
    return lat.abs() <= 90 && lon.abs() <= 180 ? [lon, lat] : null;
  }
  final part = RegExp(r"(\d+(?:\.\d+)?)\s*°?\s*(?:(\d+(?:\.\d+)?)\s*'?)?\s*(?:(\d+(?:\.\d+)?)\s*\x22?)?\s*([NSEW])");
  final ms = part.allMatches(s).toList();
  if (ms.length != 2) return null;
  double? lat, lon;
  for (final m in ms) {
    final v = double.parse(m.group(1)!) + (double.tryParse(m.group(2) ?? '') ?? 0) / 60 + (double.tryParse(m.group(3) ?? '') ?? 0) / 3600;
    switch (m.group(4)) {
      case 'N':
        lat = v;
      case 'S':
        lat = -v;
      case 'E':
        lon = v;
      case 'W':
        lon = -v;
    }
  }
  if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) return null;
  return [lon, lat];
}
