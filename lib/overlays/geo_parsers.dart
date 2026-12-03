/// KML / KMZ / GPX / GeoJSON → GeoJSON FeatureCollection (WGS 84). Pure Dart.
///
/// Every feature keeps its name/description and simple attributes as properties; nothing is
/// silently dropped — unsupported elements are counted in [ParsedGeo.notes].
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../wmp/wmp_manifest.dart' show BBox;

class ParsedGeo {
  ParsedGeo(this.features, this.notes);
  final List<Map<String, Object?>> features;
  final List<String> notes;

  Map<String, Object?> get collection => {'type': 'FeatureCollection', 'features': features};

  BBox? get bbox {
    double? w, s, e, n;
    void visit(Object? c) {
      if (c is List && c.length >= 2 && c[0] is num && c[1] is num) {
        final x = (c[0] as num).toDouble(), y = (c[1] as num).toDouble();
        w = w == null || x < w! ? x : w;
        e = e == null || x > e! ? x : e;
        s = s == null || y < s! ? y : s;
        n = n == null || y > n! ? y : n;
      } else if (c is List) {
        c.forEach(visit);
      }
    }

    for (final f in features) {
      final g = f['geometry'] as Map?;
      if (g == null) continue;
      if (g['type'] == 'GeometryCollection') {
        for (final x in (g['geometries'] as List? ?? const [])) {
          visit((x as Map)['coordinates']);
        }
      } else {
        visit(g['coordinates']);
      }
    }
    return w == null ? null : BBox(w!, s!, e!, n!);
  }

  Set<String> get geometryKinds {
    final out = <String>{};
    for (final f in features) {
      final t = (f['geometry'] as Map?)?['type'] as String? ?? '';
      out.add(t.contains('Point') ? 'point' : t.contains('Line') ? 'line' : t.contains('Polygon') ? 'polygon' : 'other');
    }
    return out;
  }
}

class GeoParseException implements Exception {
  GeoParseException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Dispatch on the file extension.
ParsedGeo parseGeoFile(String fileName, Uint8List bytes) {
  final ext = fileName.toLowerCase().split('.').last;
  switch (ext) {
    case 'kml':
      return parseKml(utf8.decode(bytes, allowMalformed: true));
    case 'kmz':
      return parseKml(kmzToKml(bytes));
    case 'gpx':
      return parseGpx(utf8.decode(bytes, allowMalformed: true));
    case 'geojson':
    case 'json':
      return parseGeoJson(utf8.decode(bytes, allowMalformed: true));
    default:
      throw GeoParseException('Unsupported file type .$ext');
  }
}

String kmzToKml(Uint8List bytes) {
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw GeoParseException('This KMZ is not a valid ZIP archive.');
  }
  final kmls = zip.files.where((f) => f.isFile && f.name.toLowerCase().endsWith('.kml')).toList()
    ..sort((a, b) => (a.name.toLowerCase() == 'doc.kml' ? 0 : 1).compareTo(b.name.toLowerCase() == 'doc.kml' ? 0 : 1));
  if (kmls.isEmpty) throw GeoParseException('The KMZ contains no .kml file.');
  return utf8.decode(kmls.first.content as List<int>, allowMalformed: true);
}

XmlDocument _xml(String text, String what) {
  try {
    return XmlDocument.parse(text);
  } on XmlException catch (e) {
    throw GeoParseException('Not a valid $what file: ${e.message}');
  }
}

String? _childText(XmlElement e, String local) {
  for (final c in e.childElements) {
    if (c.name.local == local) {
      final t = c.innerText.trim();
      return t.isEmpty ? null : t;
    }
  }
  return null;
}

// ---------------------------------------------------------------- KML
ParsedGeo parseKml(String text) {
  final doc = _xml(text, 'KML');
  final features = <Map<String, Object?>>[];
  final notes = <String>[];
  var skipped = 0;
  for (final pm in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'Placemark')) {
    final geoms = <Map<String, Object?>>[];
    for (final g in pm.childElements) {
      final parsed = _kmlGeometry(g);
      if (parsed != null) geoms.addAll(parsed);
    }
    if (geoms.isEmpty) {
      skipped++;
      continue;
    }
    final props = <String, Object?>{};
    final name = _childText(pm, 'name');
    if (name != null) props['name'] = name;
    final desc = _childText(pm, 'description');
    if (desc != null) props['description'] = desc.replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    for (final d in pm.descendants.whereType<XmlElement>()) {
      if (d.name.local == 'Data' && d.getAttribute('name') != null) {
        props[d.getAttribute('name')!] = _childText(d, 'value');
      } else if (d.name.local == 'SimpleData' && d.getAttribute('name') != null) {
        props[d.getAttribute('name')!] = d.innerText.trim();
      }
    }
    features.add({
      'type': 'Feature',
      'properties': props,
      'geometry': geoms.length == 1 ? geoms.single : {'type': 'GeometryCollection', 'geometries': geoms},
    });
  }
  if (skipped > 0) notes.add('$skipped placemark(s) without supported geometry were skipped.');
  final overlays = doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'GroundOverlay').length;
  if (overlays > 0) notes.add('$overlays image overlay(s) (GroundOverlay) are not shown yet.');
  if (features.isEmpty) throw GeoParseException('No points, lines or polygons found in this KML.');
  return ParsedGeo(features, notes);
}

List<List<double>> _kmlCoords(String? text) {
  if (text == null) return const [];
  final out = <List<double>>[];
  for (final tuple in text.trim().split(RegExp(r'\s+'))) {
    final parts = tuple.split(',');
    if (parts.length < 2) continue;
    final x = double.tryParse(parts[0]), y = double.tryParse(parts[1]);
    if (x != null && y != null) out.add([x, y]);
  }
  return out;
}

List<Map<String, Object?>>? _kmlGeometry(XmlElement g) {
  switch (g.name.local) {
    case 'Point':
      final c = _kmlCoords(_childText(g, 'coordinates'));
      return c.isEmpty ? null : [{'type': 'Point', 'coordinates': c.first}];
    case 'LineString':
      final c = _kmlCoords(_childText(g, 'coordinates'));
      return c.length < 2 ? null : [{'type': 'LineString', 'coordinates': c}];
    case 'LinearRing':
      final c = _kmlCoords(_childText(g, 'coordinates'));
      return c.length < 4 ? null : [{'type': 'Polygon', 'coordinates': [c]}];
    case 'Polygon':
      List<List<double>> ring(XmlElement boundary) {
        final lr = boundary.descendants.whereType<XmlElement>().where((e) => e.name.local == 'LinearRing').firstOrNull;
        return lr == null ? const [] : _kmlCoords(_childText(lr, 'coordinates'));
      }
      final rings = <List<List<double>>>[];
      for (final b in g.childElements) {
        if (b.name.local == 'outerBoundaryIs') rings.insert(0, ring(b));
        if (b.name.local == 'innerBoundaryIs') rings.add(ring(b));
      }
      rings.removeWhere((r) => r.length < 4);
      return rings.isEmpty ? null : [{'type': 'Polygon', 'coordinates': rings}];
    case 'MultiGeometry':
      final out = <Map<String, Object?>>[];
      for (final c in g.childElements) {
        out.addAll(_kmlGeometry(c) ?? const []);
      }
      return out.isEmpty ? null : out;
    default:
      return null;
  }
}

// ---------------------------------------------------------------- GPX
ParsedGeo parseGpx(String text) {
  final doc = _xml(text, 'GPX');
  final features = <Map<String, Object?>>[];
  List<double>? pt(XmlElement e) {
    final lat = double.tryParse(e.getAttribute('lat') ?? ''), lon = double.tryParse(e.getAttribute('lon') ?? '');
    return lat == null || lon == null ? null : [lon, lat];
  }

  Map<String, Object?> props(XmlElement e, String kind) => {
        'gpx_type': kind,
        if (_childText(e, 'name') != null) 'name': _childText(e, 'name'),
        if (_childText(e, 'desc') != null) 'description': _childText(e, 'desc'),
        if (_childText(e, 'ele') != null) 'elevation': double.tryParse(_childText(e, 'ele')!),
        if (_childText(e, 'time') != null) 'time': _childText(e, 'time'),
      };

  final all = doc.descendants.whereType<XmlElement>();
  for (final w in all.where((e) => e.name.local == 'wpt')) {
    final c = pt(w);
    if (c != null) features.add({'type': 'Feature', 'properties': props(w, 'waypoint'), 'geometry': {'type': 'Point', 'coordinates': c}});
  }
  for (final r in all.where((e) => e.name.local == 'rte')) {
    final c = [for (final p in r.childElements.where((e) => e.name.local == 'rtept')) ?pt(p)];
    if (c.length >= 2) features.add({'type': 'Feature', 'properties': props(r, 'route'), 'geometry': {'type': 'LineString', 'coordinates': c}});
  }
  for (final t in all.where((e) => e.name.local == 'trk')) {
    final segs = <List<List<double>>>[];
    for (final s in t.childElements.where((e) => e.name.local == 'trkseg')) {
      final c = [for (final p in s.childElements.where((e) => e.name.local == 'trkpt')) ?pt(p)];
      if (c.length >= 2) segs.add(c);
    }
    if (segs.isEmpty) continue;
    features.add({
      'type': 'Feature',
      'properties': props(t, 'track'),
      'geometry': segs.length == 1 ? {'type': 'LineString', 'coordinates': segs.single} : {'type': 'MultiLineString', 'coordinates': segs},
    });
  }
  if (features.isEmpty) throw GeoParseException('No waypoints, routes or tracks found in this GPX.');
  return ParsedGeo(features, const []);
}

// ---------------------------------------------------------------- GeoJSON
ParsedGeo parseGeoJson(String text) {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    throw GeoParseException('Not a valid GeoJSON file.');
  }
  if (json is! Map) throw GeoParseException('Not a valid GeoJSON file.');
  final notes = <String>[];
  final crs = (json['crs'] as Map?)?['properties']?['name']?.toString() ?? '';
  if (crs.isNotEmpty && !RegExp(r'4326|CRS84').hasMatch(crs)) {
    throw GeoParseException('This GeoJSON uses $crs. Only WGS 84 (EPSG:4326) GeoJSON can be opened — '
        'reproject it, or add it to the project in WanoMaps Builder.');
  }
  final features = <Map<String, Object?>>[];
  switch (json['type']) {
    case 'FeatureCollection':
      for (final f in (json['features'] as List? ?? const [])) {
        if (f is Map && f['geometry'] is Map) {
          features.add({'type': 'Feature', 'properties': (f['properties'] as Map?)?.cast<String, Object?>() ?? {}, 'geometry': f['geometry']});
        }
      }
    case 'Feature':
      if (json['geometry'] is Map) features.add({'type': 'Feature', 'properties': json['properties'] ?? {}, 'geometry': json['geometry']});
    default:
      if (json['coordinates'] != null || json['geometries'] != null) {
        features.add({'type': 'Feature', 'properties': <String, Object?>{}, 'geometry': json});
      }
  }
  if (features.isEmpty) throw GeoParseException('No features found in this GeoJSON.');
  final parsed = ParsedGeo(features, notes);
  final b = parsed.bbox;
  if (b != null && (b.west.abs() > 180 || b.east.abs() > 180 || b.south.abs() > 90 || b.north.abs() > 90)) {
    throw GeoParseException('Coordinates are not longitude/latitude (projected data?). Reproject to WGS 84 first.');
  }
  return parsed;
}
