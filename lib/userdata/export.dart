/// Export of user data (annotations, tracks) to GPX, KML, KMZ and GeoJSON. Pure Dart.
///
/// Coordinates are written with 7 decimals (~1 cm). WMP project data is never exported or changed
/// here — only what the user created in the Viewer.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'annotation.dart';
import 'track.dart';

String _x(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
String _c(double v) => v.toStringAsFixed(7);
/// The user's own fields, renamed `attr_<name>` where they would hide one of the app's.
Map<String, String> _userFields(Annotation a, Iterable<String> ours) =>
    {for (final e in a.attributes.entries) (ours.contains(e.key) ? 'attr_${e.key}' : e.key): e.value};

String _data(String k, String v) => '<Data name="$k"><value>${_x(v)}</value></Data>';

/// GPX 1.1: markers → waypoints, lines/measurements → routes, tracks → tracks (one segment per pause).
/// Polygons have no GPX equivalent and are written as closed routes.
String toGpx({List<Annotation> annotations = const [], List<(Track, List<TrackPoint>)> tracks = const []}) {
  final b = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<gpx version="1.1" creator="WanoMaps" xmlns="http://www.topografix.com/GPX/1/1">');
  for (final a in annotations.where((a) => a.geometryType == 'Point')) {
    final p = a.point;
    b.writeln('  <wpt lat="${_c(p[1])}" lon="${_c(p[0])}">');
    b.writeln('    <time>${a.created.toUtc().toIso8601String()}</time>');
    b.writeln('    <name>${_x(a.displayName)}</name>');
    // GPX has no attribute fields: the user's fields go into the description as "name: value" lines
    final desc = [a.description, a.notes, for (final e in a.attributes.entries) '${e.key}: ${e.value}'].where((s) => s.isNotEmpty);
    if (desc.isNotEmpty) b.writeln('    <desc>${_x(desc.join('\n'))}</desc>');
    if (a.kind == AnnotationKind.marker) b.writeln('    <type>${_x(categoryOf(a.category).label)}</type>');
    b.writeln('  </wpt>');
  }
  for (final a in annotations.where((a) => a.geometryType != 'Point')) {
    b.writeln('  <rte>');
    b.writeln('    <name>${_x(a.displayName)}</name>');
    if (a.description.isNotEmpty) b.writeln('    <desc>${_x(a.description)}</desc>');
    final pts = a.geometryType == 'Polygon' ? [...a.coordinates, a.coordinates.first] : a.coordinates;
    for (final p in pts) {
      b.writeln('    <rtept lat="${_c(p[1])}" lon="${_c(p[0])}"/>');
    }
    b.writeln('  </rte>');
  }
  for (final (t, pts) in tracks) {
    b.writeln('  <trk>');
    b.writeln('    <name>${_x(t.name)}</name>');
    int? seg;
    for (final p in pts) {
      if (p.segment != seg) {
        if (seg != null) b.writeln('    </trkseg>');
        b.writeln('    <trkseg>');
        seg = p.segment;
      }
      b.write('      <trkpt lat="${_c(p.lat)}" lon="${_c(p.lon)}">');
      if (p.alt != null) b.write('<ele>${p.alt!.toStringAsFixed(1)}</ele>');
      b.write('<time>${p.time.toUtc().toIso8601String()}</time>');
      b.writeln('</trkpt>');
    }
    if (seg != null) b.writeln('    </trkseg>');
    b.writeln('  </trk>');
  }
  b.writeln('</gpx>');
  return b.toString();
}

String _kmlColor(String hex, double alpha) {
  final h = hex.replaceAll('#', '').padRight(6, '0');
  final a = (alpha.clamp(0, 1) * 255).round().toRadixString(16).padLeft(2, '0');
  return '$a${h.substring(4, 6)}${h.substring(2, 4)}${h.substring(0, 2)}'; // KML is aabbggrr
}

/// KML 2.2 with per-feature styles.
String toKml({List<Annotation> annotations = const [], List<(Track, List<TrackPoint>)> tracks = const [], String name = 'WanoMaps'}) {
  final b = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<kml xmlns="http://www.opengis.net/kml/2.2"><Document>')
    ..writeln('<name>${_x(name)}</name>');
  String coords(List<List<double>> pts) => pts.map((p) => '${_c(p[0])},${_c(p[1])},0').join(' ');
  for (final a in annotations) {
    b.writeln('<Placemark>');
    b.writeln('<name>${_x(a.displayName)}</name>');
    final desc = [a.description, a.notes].where((s) => s.isNotEmpty).join('\n');
    if (desc.isNotEmpty) b.writeln('<description>${_x(desc)}</description>');
    b.writeln('<TimeStamp><when>${a.created.toUtc().toIso8601String()}</when></TimeStamp>');
    b.writeln('<Style><IconStyle><color>${_kmlColor(a.color, 1)}</color></IconStyle>'
        '<LineStyle><color>${_kmlColor(a.color, 1)}</color><width>${a.lineWidth}</width></LineStyle>'
        '<PolyStyle><color>${_kmlColor(a.color, a.fillOpacity)}</color></PolyStyle></Style>');
    b.writeln('<ExtendedData>'
        '<Data name="kind"><value>${a.kind.name}</value></Data>'
        '${a.kind == AnnotationKind.marker ? '<Data name="category"><value>${_x(categoryOf(a.category).label)}</value></Data>' : ''}'
        '${a.geometryType == 'LineString' ? _data('length_m', a.length.toStringAsFixed(2)) : ''}'
        '${a.geometryType == 'Polygon' ? _data('area_m2', a.area.toStringAsFixed(1)) + _data('perimeter_m', a.length.toStringAsFixed(2)) : ''}'
        '${_userFields(a, const ['name', 'description', 'kind', 'category', 'length_m', 'area_m2', 'perimeter_m']).entries.map((e) => _data(e.key, e.value)).join()}'
        '</ExtendedData>');
    switch (a.geometryType) {
      case 'Point':
        b.writeln('<Point><coordinates>${coords([a.point])}</coordinates></Point>');
      case 'LineString':
        b.writeln('<LineString><tessellate>1</tessellate><coordinates>${coords(a.coordinates)}</coordinates></LineString>');
      default:
        b.writeln('<Polygon><outerBoundaryIs><LinearRing><coordinates>${coords([...a.coordinates, a.coordinates.first])}'
            '</coordinates></LinearRing></outerBoundaryIs></Polygon>');
    }
    b.writeln('</Placemark>');
  }
  for (final (t, pts) in tracks) {
    b.writeln('<Placemark><name>${_x(t.name)}</name>');
    b.writeln('<Style><LineStyle><color>${_kmlColor(t.color, 1)}</color><width>4</width></LineStyle></Style>');
    b.writeln('<ExtendedData>${_data('kind', 'track')}${_data('length_m', t.meters.toStringAsFixed(1))}${_data('points', '${pts.length}')}</ExtendedData>');
    b.writeln('<MultiGeometry>');
    final segs = <List<List<double>>>[];
    int? seg;
    for (final p in pts) {
      if (p.segment != seg) segs.add([]);
      seg = p.segment;
      segs.last.add(p.lonLat);
    }
    for (final s in segs.where((s) => s.length > 1)) {
      b.writeln('<LineString><tessellate>1</tessellate><coordinates>${coords(s)}</coordinates></LineString>');
    }
    b.writeln('</MultiGeometry></Placemark>');
  }
  b.writeln('</Document></kml>');
  return b.toString();
}

/// KMZ: the KML zipped as doc.kml.
Uint8List toKmz(String kml) {
  final bytes = utf8.encode(kml);
  final archive = Archive()..addFile(ArchiveFile('doc.kml', bytes.length, bytes));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Map<String, Object?> _withUserFields(Annotation a, Map<String, Object?> ours) => {...ours, ..._userFields(a, ours.keys)};

/// GeoJSON FeatureCollection (RFC 7946, WGS 84) with all user attributes.
String toGeoJson({List<Annotation> annotations = const [], List<(Track, List<TrackPoint>)> tracks = const []}) {
  final features = <Map<String, Object?>>[
    for (final a in annotations)
      {
        'type': 'Feature',
        'properties': _withUserFields(a, {
          'name': a.displayName,
          'kind': a.kind.name,
          if (a.kind == AnnotationKind.marker) 'category': categoryOf(a.category).label,
          'description': a.description,
          'notes': a.notes,
          'color': a.color,
          'created': a.created.toUtc().toIso8601String(),
          'modified': a.modified.toUtc().toIso8601String(),
          if (a.geometryType == 'LineString') 'length_m': double.parse(a.length.toStringAsFixed(2)),
          if (a.geometryType == 'Polygon') ...{
            'area_m2': double.parse(a.area.toStringAsFixed(1)),
            'perimeter_m': double.parse(a.length.toStringAsFixed(2)),
          },
        }),
        'geometry': a.geometry,
      },
    for (final (t, pts) in tracks)
      if (t.toFeature(pts) case final f?)
        {
          ...f,
          'properties': {
            'name': t.name,
            'kind': 'track',
            'start': t.start?.toUtc().toIso8601String(),
            'end': t.end?.toUtc().toIso8601String(),
            'length_m': double.parse(t.meters.toStringAsFixed(1)),
            'points': pts.length,
          },
        },
  ];
  return const JsonEncoder.withIndent(' ').convert({'type': 'FeatureCollection', 'features': features});
}

/// What an export contains, by type, in words: "2 polygon(s) · 3 marker(s) · 1 track(s)".
/// Shown before saving, so the user knows exactly what goes into the file.
String exportSummary(Iterable<Annotation> annotations, Iterable<Track> tracks) {
  int count(String g) => annotations.where((a) => a.geometryType == g).length;
  final parts = [
    if (count('Polygon') > 0) '${count('Polygon')} polygon(s)',
    if (count('LineString') > 0) '${count('LineString')} line(s)',
    if (count('Point') > 0) '${count('Point')} marker(s)',
    if (tracks.isNotEmpty) '${tracks.length} track(s)',
  ];
  return parts.isEmpty ? 'nothing' : parts.join(' · ');
}

/// Local calendar day of an item, for "export by date" (null when the date is unknown).
DateTime? exportDay(DateTime? t) => t == null ? null : DateTime(t.year, t.month, t.day);
