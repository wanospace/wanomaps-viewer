/// Fire detections near plantation blocks. Pure Dart.
///
/// Distances use a local equirectangular projection around each detection (error well below 0.5 %
/// at block scale near the equator) — ample for 375 m / 1 km satellite pixels. A detection's location
/// is its pixel centre, so "inside" means the pixel centre falls inside the block, not that the fire
/// is confirmed there.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../wmp/gpkg_reader.dart';
import '../wmp/wmp_manifest.dart';

/// A ring stored flat: lon0, lat0, lon1, lat1, … (compact: a 1 000-block layer stays a few MB).
typedef Ring = Float64List;

/// One block (or estate / afdeling polygon) from a project layer.
class AreaFeature {
  AreaFeature({
    required this.layerUid,
    required this.layerName,
    required this.fid,
    required this.name,
    required this.group,
    required this.polygons,
  }) : bbox = _bbox(polygons);

  /// From GeoJSON-style nested coordinates (polygons → rings → [lon, lat]).
  factory AreaFeature.nested({
    required String layerUid,
    required String layerName,
    required int fid,
    required String name,
    required String group,
    required List<List<List<List<double>>>> polygons,
  }) =>
      AreaFeature(
        layerUid: layerUid,
        layerName: layerName,
        fid: fid,
        name: name,
        group: group,
        polygons: [
          for (final poly in polygons) [for (final r in poly) Float64List.fromList([for (final pt in r) ...pt.take(2)])]
        ],
      );

  final String layerUid, layerName, name, group;
  final int fid;

  /// polygons → rings (first = outer, rest = holes)
  final List<List<Ring>> polygons;
  final List<double> bbox; // west, south, east, north

  String get label => group.isEmpty ? name : '$name · $group';

  Map<String, Object?> get geometry {
    List<List<double>> ring(Ring r) => [for (var i = 0; i + 1 < r.length; i += 2) [r[i], r[i + 1]]];
    final polys = [for (final p in polygons) [for (final r in p) ring(r)]];
    return polys.length == 1 ? {'type': 'Polygon', 'coordinates': polys.first} : {'type': 'MultiPolygon', 'coordinates': polys};
  }

  static List<double> _bbox(List<List<Ring>> polys) {
    var w = double.infinity, s = double.infinity, e = -double.infinity, n = -double.infinity;
    for (final poly in polys) {
      final r = poly.first;
      for (var i = 0; i + 1 < r.length; i += 2) {
        if (r[i] < w) w = r[i];
        if (r[i] > e) e = r[i];
        if (r[i + 1] < s) s = r[i + 1];
        if (r[i + 1] > n) n = r[i + 1];
      }
    }
    return [w, s, e, n];
  }
}

/// Field names that usually hold the block name / its grouping, in order of preference.
const kBlockNameFields = ['BLOK', 'BLOCK', 'NO_BLOK', 'KODE_BLOK', 'NAMA_BLOK', 'BLOCK_ID', 'NAMA', 'NAME'];
const kBlockGroupFields = ['AFDELING', 'AFD', 'DIVISI', 'DIVISION', 'ESTATE', 'KEBUN'];

String? guessField(List<String> fields, List<String> preferred) {
  final upper = {for (final f in fields) f.toUpperCase(): f};
  for (final p in preferred) {
    if (upper.containsKey(p)) return upper[p];
  }
  return null;
}

Ring _ring(Object? r) {
  final pts = r as List;
  final out = Float64List(pts.length * 2);
  for (var i = 0; i < pts.length; i++) {
    final pt = pts[i] as List;
    out[2 * i] = (pt[0] as num).toDouble();
    out[2 * i + 1] = (pt[1] as num).toDouble();
  }
  return out;
}

/// Polygons of a GeoJSON / GeoPackage geometry (Polygon, MultiPolygon, collections of them).
List<List<Ring>> polygonsOf(String type, Object? coords, {List<(String, Object?)> parts = const []}) {
  switch (type) {
    case 'Polygon':
      return [
        [for (final r in coords as List) _ring(r)]
      ];
    case 'MultiPolygon':
      return [
        for (final poly in coords as List) [for (final r in poly as List) _ring(r)]
      ];
    case 'GeometryCollection':
      return [for (final (t, c) in parts) ...polygonsOf(t, c)];
    default:
      return const [];
  }
}

AreaFeature? _area(String layerUid, String layerName, int fid, Map<String, Object?> attrs, List<List<Ring>> polys,
    String nameField, String? groupField) {
  if (polys.isEmpty || polys.every((p) => p.isEmpty || p.first.length < 6)) return null;
  final name = '${attrs[nameField] ?? ''}'.trim();
  final group = groupField == null ? '' : '${attrs[groupField] ?? ''}'.trim();
  return AreaFeature(
      layerUid: layerUid, layerName: layerName, fid: fid, name: name.isEmpty ? '#$fid' : name, group: group, polygons: polys);
}

/// Blocks of one layer from full GeoPackage records. Features without polygon geometry are skipped.
List<AreaFeature> areasFromRecords(Iterable<FeatureRecord> records,
    {required String layerUid, required String layerName, required String nameField, String? groupField}) {
  final out = <AreaFeature>[];
  for (final r in records) {
    final g = r.geometry;
    final polys = polygonsOf(g.type, g.coordinates, parts: [for (final x in g.geometries) (x.type, x.coordinates)]);
    final a = _area(layerUid, layerName, r.wmpFid, r.attributes, polys, nameField, groupField);
    if (a != null) out.add(a);
  }
  return out;
}

/// Blocks of one layer for the phone: geometry from the project's display copy (simplified to ~1 m
/// for big layers — far finer than a 375 m satellite pixel), names from the GeoPackage attributes.
/// Falls back to the full geometry when there is no display copy.
List<AreaFeature> loadBlockAreas(GpkgReader gpkg, WmpLayer layer, String displayGeoJson,
    {required String nameField, String? groupField}) {
  final file = File(displayGeoJson);
  if (!file.existsSync()) {
    return areasFromRecords(gpkg.all(layer), layerUid: layer.uid, layerName: layer.name, nameField: nameField, groupField: groupField);
  }
  final attrs = <int, Map<String, Object?>>{for (final r in gpkg.all(layer, geometry: false)) r.wmpFid: r.attributes};
  final fc = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final out = <AreaFeature>[];
  for (final f in (fc['features'] as List? ?? const [])) {
    final props = (f as Map)['properties'] as Map?;
    final fid = (props?['wmp_fid'] as num?)?.toInt();
    final g = f['geometry'] as Map?;
    if (fid == null || g == null) continue;
    final polys = polygonsOf('${g['type']}', g['coordinates'],
        parts: [for (final x in (g['geometries'] as List? ?? const [])) ('${(x as Map)['type']}', x['coordinates'])]);
    final a = _area(layer.uid, layer.name, fid, attrs[fid] ?? const {}, polys, nameField, groupField);
    if (a != null) out.add(a);
  }
  return out;
}

const _mPerDegLat = 110574.0;
double _mPerDegLon(double lat) => 111320.0 * math.cos(lat * math.pi / 180);

/// Distance in metres from `[lon, lat]` to the area (0 when inside).
double distanceToArea(double lon, double lat, AreaFeature a) {
  final kx = _mPerDegLon(lat);
  var best = double.infinity;
  for (final poly in a.polygons) {
    var inside = false;
    for (final (ri, ring) in poly.indexed) {
      var inRing = false;
      final n = ring.length ~/ 2;
      for (var i = 0, j = n - 1; i < n; j = i++) {
        final xi = ring[2 * i], yi = ring[2 * i + 1], xj = ring[2 * j], yj = ring[2 * j + 1];
        if ((yi > lat) != (yj > lat) && lon < (xj - xi) * (lat - yi) / (yj - yi) + xi) inRing = !inRing;
        // distance to segment in local metres
        final ax = (xj - lon) * kx, ay = (yj - lat) * _mPerDegLat;
        final bx = (xi - lon) * kx, by = (yi - lat) * _mPerDegLat;
        final dx = bx - ax, dy = by - ay;
        final len2 = dx * dx + dy * dy;
        var t = len2 == 0 ? 0.0 : -(ax * dx + ay * dy) / len2;
        t = t.clamp(0.0, 1.0);
        final px = ax + t * dx, py = ay + t * dy;
        final d = math.sqrt(px * px + py * py);
        if (d < best) best = d;
      }
      if (ri == 0) {
        inside = inRing;
      } else if (inRing) {
        inside = false; // inside a hole
      }
    }
    if (inside) return 0;
  }
  return best;
}

/// The closest area within [maxMetres], or null.
({AreaFeature area, double metres})? nearestArea(double lon, double lat, List<AreaFeature> areas, double maxMetres) {
  final dLat = maxMetres / _mPerDegLat, dLon = maxMetres / _mPerDegLon(lat);
  ({AreaFeature area, double metres})? best;
  for (final a in areas) {
    final b = a.bbox;
    if (lon < b[0] - dLon || lon > b[2] + dLon || lat < b[1] - dLat || lat > b[3] + dLat) continue;
    final d = distanceToArea(lon, lat, a);
    if (d <= maxMetres && (best == null || d < best.metres)) best = (area: a, metres: d);
    if (d == 0) break;
  }
  return best;
}

class AreaHits {
  AreaHits(this.area);
  final AreaFeature area;
  int inside = 0, near = 0;
  double nearest = double.infinity;
  int newestMs = 0;
  final List<Map<String, Object?>> detections = []; // properties + 'near_m'
}

class ProximityReport {
  ProximityReport(this.hits, this.bufferMetres, this.inside, this.near);
  final List<AreaHits> hits; // only areas with at least one detection inside or within the buffer
  final double bufferMetres;
  final int inside, near; // detections, each counted once (nearest area)

  int get total => inside + near;
  static final empty = ProximityReport(const [], 0, 0, 0);
}

/// Each detection is assigned to its nearest area within [bufferMetres]; areas are sorted by
/// detections inside, then nearby, then distance.
ProximityReport computeProximity(List<Map<String, Object?>> fireFeatures, List<AreaFeature> areas, double bufferMetres) {
  if (areas.isEmpty || fireFeatures.isEmpty) return ProximityReport(const [], bufferMetres, 0, 0);
  final byArea = <AreaFeature, AreaHits>{};
  var inside = 0, near = 0;
  for (final f in fireFeatures) {
    final props = (f['properties'] as Map).cast<String, Object?>();
    final lon = (props['lon'] as num?)?.toDouble(), lat = (props['lat'] as num?)?.toDouble();
    if (lon == null || lat == null) continue;
    final n = nearestArea(lon, lat, areas, bufferMetres);
    if (n == null) continue;
    final h = byArea.putIfAbsent(n.area, () => AreaHits(n.area));
    if (n.metres == 0) {
      h.inside++;
      inside++;
    } else {
      h.near++;
      near++;
    }
    h.nearest = math.min(h.nearest, n.metres);
    h.newestMs = math.max(h.newestMs, (props['ms'] as num?)?.toInt() ?? 0);
    h.detections.add({...props, 'near_m': n.metres});
  }
  final hits = byArea.values.toList()
    ..sort((a, b) {
      final c = b.inside.compareTo(a.inside);
      if (c != 0) return c;
      final d = b.near.compareTo(a.near);
      return d != 0 ? d : a.nearest.compareTo(b.nearest);
    });
  return ProximityReport(hits, bufferMetres, inside, near);
}

/// Rounded distance for detections (their location is only known to the pixel).
String formatNearDistance(double m) => m == 0
    ? 'inside'
    : m < 1000
        ? '${(m / 10).round() * 10} m'
        : '${(m / 1000).toStringAsFixed(m < 10000 ? 1 : 0)} km';
