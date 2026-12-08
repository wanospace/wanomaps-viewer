import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/geo/geodesy.dart';
import 'package:wanomaps_viewer/userdata/annotation.dart';
import 'package:wanomaps_viewer/userdata/export.dart';
import 'package:wanomaps_viewer/userdata/track.dart';
import 'package:xml/xml.dart';

void main() {
  group('geodesy', () {
    test('Vincenty matches the published Flinders Peak → Buninyong case', () {
      // Vincenty (1975) test line: 54 972.271 m
      final d = distance([144.42486788888889, -37.95103341666667], [143.92649552777777, -37.65282113888889]);
      expect(d, closeTo(54972.271, 0.01));
    });

    test('one degree of longitude on the equator', () => expect(distance([0, 0], [1, 0]), closeTo(111319.49, 0.01)));

    test('coincident points', () => expect(distance([117, 0.5], [117, 0.5]), 0));

    test('area of a 1 km UTM-like square near the equator ≈ 100 ha', () {
      // 0.00898315° ≈ 1 km at the equator (both axes, within 0.7 %)
      const dLat = 1000 / 110574.0, dLon = 1000 / 111319.5;
      final ring = [
        [117.0, 0.0],
        [117.0 + dLon, 0.0],
        [117.0 + dLon, dLat],
        [117.0, dLat],
      ];
      expect(ringArea(ring), closeTo(1e6, 1e6 * 0.005));
      expect(perimeter(ring), closeTo(4000, 4));
    });

    test('ring orientation and closing point do not matter', () {
      final r = [
        [0.0, 0.0],
        [0.01, 0.0],
        [0.01, 0.01],
      ];
      expect(ringArea(r), closeTo(ringArea([...r.reversed, r.last]), 1e-6));
    });

    test('bearing east and north', () {
      expect(bearing([0, 0], [1, 0]), closeTo(90, 1e-9));
      expect(bearing([0, 0], [0, 1]), closeTo(0, 1e-9));
    });

    test('coordinate parsing', () {
      expect(parseCoordinate('-0.5, 117.25'), [117.25, -0.5]);
      expect(parseCoordinate('0.5 117.25'), [117.25, 0.5]);
      final dms = parseCoordinate('0°30\'00"S 117°15\'00"E')!;
      expect(dms[0], closeTo(117.25, 1e-9));
      expect(dms[1], closeTo(-0.5, 1e-9));
      expect(parseCoordinate('117.25 E 0.5 N'), [117.25, 0.5]);
      expect(parseCoordinate('95, 200'), isNull);
      expect(parseCoordinate('Samarinda'), isNull);
    });

    test('DMS formatting rounds into the next minute', () {
      expect(formatCoord(0.5, true, true), '0°30′00.00″N');
      expect(formatCoord(-117.999999999, false, true), '118°00′00.00″W');
    });
  });

  group('annotations', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('ann'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('round trip keeps every field and unknown keys', () {
      final a = Annotation(
        id: 'a1',
        kind: AnnotationKind.marker,
        geometryType: 'Point',
        coordinates: [
          [117.1234567, 0.7654321]
        ],
        name: 'Pos & "jaga"',
        category: 'survey',
        color: '#1E88E5',
        notes: 'n',
        extra: {'future_key': 42},
      );
      final store = AnnotationStore(tmp.path)..save([a]);
      final b = store.load().single;
      expect(b.toJson(), a.toJson());
      expect(b.extra['future_key'], 42);
    });

    test('own fields round-trip, and files without them still load', () {
      final a = Annotation(id: 'f', kind: AnnotationKind.marker, geometryType: 'Point', coordinates: [
        [117.0, -0.5]
      ], attributes: {'Owner': 'PT X', 'Status': ''});
      final store = AnnotationStore(tmp.path)..save([a]);
      expect(store.load().single.attributes, {'Owner': 'PT X', 'Status': ''});
      expect(store.load().single.attributes.keys, ['Owner', 'Status'], reason: 'order kept');
      final old = Annotation.fromJson({'id': 'o', 'kind': 'marker', 'geometry_type': 'Point', 'coordinates': [[117.0, -0.5]]});
      expect(old.attributes, isEmpty);
      expect(old.toJson().containsKey('attributes'), isFalse, reason: 'files stay as they were until fields are added');
    });

    test('damaged file is kept, not overwritten', () {
      File('${tmp.path}/annotations.json').writeAsStringSync('{broken');
      expect(AnnotationStore(tmp.path).load(), isEmpty);
      expect(tmp.listSync().where((f) => f.path.contains('.damaged-')), hasLength(1));
    });

    test('polygon geometry is closed for GeoJSON', () {
      final a = Annotation(id: 'p', kind: AnnotationKind.drawing, geometryType: 'Polygon', coordinates: [
        [0, 0],
        [1, 0],
        [1, 1]
      ]);
      final ring = ((a.geometry['coordinates'] as List).first as List);
      expect(ring.first, ring.last);
      expect(ring, hasLength(4));
    });
  });

  group('tracks', () {
    test('stats skip the gap between segments', () {
      final t0 = DateTime.utc(2026, 12, 3, 8);
      final pts = [
        TrackPoint(t0, 0, 117),
        TrackPoint(t0.add(const Duration(seconds: 100)), 0, 117.001), // ~111 m
        TrackPoint(t0.add(const Duration(seconds: 1000)), 0, 117.01, segment: 1), // after a pause
        TrackPoint(t0.add(const Duration(seconds: 1100)), 0, 117.011, segment: 1), // ~111 m
      ];
      final s = TrackStats(pts);
      expect(s.meters, closeTo(222.6, 0.5));
      expect(s.moving, const Duration(seconds: 200));
      expect(s.elapsed, const Duration(seconds: 1100));
      expect(s.avgSpeed, closeTo(1.113, 0.01));
    });

    test('csv round trip', () {
      final p = TrackPoint(DateTime.utc(2026, 1, 1), -0.5, 117.25, alt: 12.3, accuracy: 4, speed: 1.5, segment: 2);
      final q = TrackPoint.fromCsv(p.toCsv())!;
      expect(q.toCsv(), p.toCsv());
    });

    test('a track never stopped (app killed) gets its summary back from the saved points', () {
      final dir = Directory.systemTemp.createTempSync('trk');
      final store = TrackStore(dir.path);
      final t = store.create(name: 'Patrol'); // recording started: summary has 0 points
      final t0 = DateTime.utc(2026, 12, 3);
      final pts = [TrackPoint(t0, 0, 117), TrackPoint(t0.add(const Duration(minutes: 1)), 0.001, 117)];
      t.pointsFile.writeAsStringSync('${pts.map((p) => p.toCsv()).join('\n')}\n'); // …then the app died
      final listed = store.list().single;
      expect(listed.pointCount, 2);
      expect(listed.meters, closeTo(110.6, 0.5));
      expect(listed.end, isNotNull);
      dir.deleteSync(recursive: true);
    });

    test('store create, summary, list, delete', () {
      final dir = Directory.systemTemp.createTempSync('trk');
      final store = TrackStore(dir.path);
      final t = store.create(name: 'Survey');
      final t0 = DateTime.utc(2026, 12, 3);
      final pts = [TrackPoint(t0, 0, 117), TrackPoint(t0.add(const Duration(minutes: 1)), 0.001, 117)];
      t.pointsFile.writeAsStringSync('${pts.map((p) => p.toCsv()).join('\n')}\n');
      store.writeSummary(t, t.points());
      final listed = store.list().single;
      expect(listed.pointCount, 2);
      expect(listed.meters, closeTo(110.6, 0.5));
      expect(listed.toFeature()!['geometry'], isA<Map>());
      store.delete(listed);
      expect(store.list(), isEmpty);
      dir.deleteSync(recursive: true);
    });
  });

  group('export', () {
    final marker = Annotation(id: 'm', kind: AnnotationKind.marker, geometryType: 'Point', coordinates: [
      [117.25, -0.5]
    ], name: 'A <b>', category: 'hotspot');
    final poly = Annotation(id: 'p', kind: AnnotationKind.measurement, geometryType: 'Polygon', coordinates: [
      [117.0, 0.0],
      [117.01, 0.0],
      [117.01, 0.01]
    ]);
    final t0 = DateTime.utc(2026, 12, 3);
    final track = Track('/x', {'id': 't', 'name': 'Trip'});
    final pts = [
      TrackPoint(t0, 0, 117, alt: 10),
      TrackPoint(t0.add(const Duration(seconds: 5)), 0.001, 117),
      TrackPoint(t0.add(const Duration(seconds: 50)), 0.002, 117, segment: 1),
      TrackPoint(t0.add(const Duration(seconds: 55)), 0.003, 117, segment: 1),
    ];

    test('GPX is valid XML with waypoint, route and two track segments', () {
      final doc = XmlDocument.parse(toGpx(annotations: [marker, poly], tracks: [(track, pts)]));
      expect(doc.findAllElements('wpt').single.getAttribute('lat'), '-0.5000000');
      expect(doc.findAllElements('name').first.innerText, 'A <b>');
      expect(doc.findAllElements('rtept'), hasLength(4)); // polygon closed
      expect(doc.findAllElements('trkseg'), hasLength(2));
      expect(doc.findAllElements('ele').single.innerText, '10.0');
    });

    test('KML and KMZ', () {
      final kml = toKml(annotations: [marker, poly], tracks: [(track, pts)]);
      final doc = XmlDocument.parse(kml);
      expect(doc.findAllElements('Placemark'), hasLength(3));
      expect(doc.findAllElements('LineString'), hasLength(2));
      // QGIS reads ExtendedData as fields: the same measurements as GeoJSON, and the track's kind
      String? data(String name) => doc.findAllElements('Data').where((d) => d.getAttribute('name') == name).firstOrNull?.innerText;
      expect(double.parse(data('area_m2')!), closeTo(poly.area, 0.1));
      expect(data('kind'), 'marker');
      expect(doc.findAllElements('Data').where((d) => d.getAttribute('name') == 'kind').last.innerText, 'track');
      final zip = ZipDecoder().decodeBytes(toKmz(kml));
      expect(zip.files.single.name, 'doc.kml');
    });

    test('own fields reach GeoJSON, KML and GPX; a clashing name is kept as attr_<name>', () {
      final m = Annotation(id: 'm2', kind: AnnotationKind.marker, geometryType: 'Point', coordinates: [
        [117.25, -0.5]
      ], attributes: {'Owner': 'PT <X>', 'name': 'clash'});
      final props = ((jsonDecode(toGeoJson(annotations: [m])) as Map)['features'] as List).single['properties'] as Map;
      expect(props['Owner'], 'PT <X>');
      expect(props['attr_name'], 'clash');
      expect(props['name'], m.displayName);
      final kml = XmlDocument.parse(toKml(annotations: [m]));
      String? data(String n) => kml.findAllElements('Data').where((d) => d.getAttribute('name') == n).firstOrNull?.innerText;
      expect(data('Owner'), 'PT <X>');
      expect(data('attr_name'), 'clash');
      expect(XmlDocument.parse(toGpx(annotations: [m])).findAllElements('desc').single.innerText, 'Owner: PT <X>\nname: clash');
    });

    test('GeoJSON carries measurements', () {
      final j = jsonDecode(toGeoJson(annotations: [marker, poly], tracks: [(track, pts)])) as Map;
      final fs = j['features'] as List;
      expect(fs, hasLength(3));
      expect((fs[1]['properties'] as Map)['area_m2'], greaterThan(600000));
      expect((fs[2]['geometry'] as Map)['type'], 'MultiLineString');
    });
  });

  test('map label: a drawn polygon shows its area, a marker only its name', () {
    final poly = Annotation(id: 'p1', kind: AnnotationKind.drawing, geometryType: 'Polygon', name: 'Block A', coordinates: [
      [117.0, -0.5], [117.0009, -0.5], [117.0009, -0.5009], [117.0, -0.5009], [117.0, -0.5]
    ]);
    final name = (poly.toFeature()['properties'] as Map)['name'] as String;
    expect(name, startsWith('Block A\n'));
    expect(name, contains('ha'));
    final pt = Annotation(id: 'm1', kind: AnnotationKind.marker, geometryType: 'Point', name: 'Well', coordinates: [[117.0, -0.5]]);
    expect((pt.toFeature()['properties'] as Map)['name'], 'Well');
  });

  test('export summary says what goes into the file; by date uses the local day', () {
    Annotation a(String g) => Annotation(id: g, kind: AnnotationKind.drawing, geometryType: g, coordinates: [[117.0, -0.5]]);
    expect(exportSummary([a('Polygon'), a('Polygon'), a('Point')], const []), '2 polygon(s) · 1 marker(s)');
    expect(exportSummary(const [], const []), 'nothing');
    expect(exportDay(DateTime(2026, 12, 8, 23, 59)), DateTime(2026, 12, 8));
    expect(exportDay(null), isNull);
  });
}
