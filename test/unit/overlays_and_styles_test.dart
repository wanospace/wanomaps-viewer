import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:test/test.dart';
import 'package:wanomaps_viewer/map/basemaps.dart';
import 'package:wanomaps_viewer/map/style_builder.dart';
import 'package:wanomaps_viewer/overlays/geo_parsers.dart';
import 'package:wanomaps_viewer/overlays/overlay_item.dart';
import 'package:wanomaps_viewer/wmp/style_translator.dart';
import 'package:wanomaps_viewer/wmp/wmp_manifest.dart';

const kml = '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2"><Document>
 <Placemark><name>Pos 1</name><description><![CDATA[<b>Gate</b>]]></description>
  <ExtendedData><Data name="AFD"><value>II</value></Data></ExtendedData>
  <Point><coordinates>117.25,0.75,0</coordinates></Point></Placemark>
 <Placemark><name>Road</name><LineString><coordinates>117.2,0.7 117.3,0.8</coordinates></LineString></Placemark>
 <Placemark><name>Block</name><Polygon><outerBoundaryIs><LinearRing><coordinates>
   117.1,0.6 117.2,0.6 117.2,0.7 117.1,0.6</coordinates></LinearRing></outerBoundaryIs></Polygon></Placemark>
 <Placemark><name>Empty</name></Placemark>
</Document></kml>''';

void main() {
  group('geo parsers', () {
    test('KML placemarks, attributes and notes', () {
      final g = parseKml(kml);
      expect(g.features, hasLength(3));
      expect((g.features[0]['properties'] as Map)['AFD'], 'II');
      expect((g.features[0]['properties'] as Map)['description'], 'Gate');
      expect(g.geometryKinds, {'point', 'line', 'polygon'});
      expect(g.notes.single, contains('1 placemark'));
      final b = g.bbox!;
      expect([b.west, b.south, b.east, b.north], [117.1, 0.6, 117.3, 0.8]);
    });

    test('KMZ unwraps doc.kml', () {
      final zip = Archive()..addFile(ArchiveFile.bytes('doc.kml', utf8.encode(kml)));
      final bytes = Uint8List.fromList(ZipEncoder().encode(zip));
      expect(parseGeoFile('x.kmz', bytes).features, hasLength(3));
    });

    test('GPX waypoints, routes, tracks', () {
      const gpx = '''<gpx version="1.1"><wpt lat="0.75" lon="117.25"><name>W1</name><ele>12.5</ele></wpt>
        <rte><rtept lat="0.7" lon="117.2"/><rtept lat="0.71" lon="117.21"/></rte>
        <trk><name>T</name><trkseg><trkpt lat="0.7" lon="117.2"/><trkpt lat="0.72" lon="117.22"/></trkseg>
             <trkseg><trkpt lat="0.73" lon="117.23"/><trkpt lat="0.74" lon="117.24"/></trkseg></trk></gpx>''';
      final g = parseGpx(gpx);
      expect(g.features.map((f) => (f['geometry'] as Map)['type']), ['Point', 'LineString', 'MultiLineString']);
      expect((g.features.first['properties'] as Map)['elevation'], 12.5);
    });

    test('GeoJSON: projected coordinates are refused with a clear message', () {
      final fc = jsonEncode({
        'type': 'FeatureCollection',
        'features': [
          {'type': 'Feature', 'properties': {}, 'geometry': {'type': 'Point', 'coordinates': [480000, 90000]}}
        ]
      });
      expect(() => parseGeoJson(fc), throwsA(isA<GeoParseException>()));
      expect(parseGeoJson('{"type":"Point","coordinates":[117,0.5]}').features, hasLength(1));
    });

    test('broken files raise GeoParseException', () {
      expect(() => parseKml('<kml><Placemark>'), throwsA(isA<GeoParseException>()));
      expect(() => parseGeoFile('a.kmz', Uint8List.fromList([1, 2, 3])), throwsA(isA<GeoParseException>()));
    });
  });

  test('rule-based labels → one filtered symbol layer per rule, bold font kept', () {
    final layer = WmpLayer(uid: 'u1', name: 'Anotasi', kind: 'vector', visible: true, geometryType: 'point', labelId: 'lab', styleId: 'st');
    final styles = {
      'symbols': {'s1': {'type': 'marker', 'shape': 'circle', 'size': 4, 'fill': '#000000'}},
      'styles': {'st': {'renderer': 'single', 'symbol': 's1'}},
      'labels': {
        'lab': {
          'field': 'LABEL',
          'font_size': 10,
          'color': '#C0392BFF',
          'rules': [
            {'filter': ['==', 'AFD', 'I'], 'field': 'LABEL', 'font_size': 10, 'color': '#C0392BFF', 'font_weight': 'bold'},
            {'filter': ['==', 'AFD', 'II'], 'field': 'LABEL', 'font_size': 10, 'color': '#1F5FA8FF'},
          ],
        }
      },
    };
    final t = translateLayerStyle(layer: layer, styles: styles, sourceId: 'src');
    final labels = t.layers.where((l) => (l['id'] as String).contains('-label')).toList();
    expect(labels, hasLength(2));
    expect(labels[0]['filter'], isNotNull);
    expect((labels[1]['paint'] as Map)['text-color'], contains('31'));
    expect(((labels[0]['layout'] as Map)['text-font'] as List).single, contains('Bold'));
  });

  test('style: all basemaps present, only the active one visible; overlays on top; offline glyphs', () {
    final basemaps = basemapCatalogue(const BasemapSettings());
    final overlay = OverlayItem('/nonexistent', {'id': 'o1', 'name': 'x', 'kind': 'vector'});
    final built = buildProjectStyle(basemaps: basemaps, activeBasemap: 's2', glyphs: 'file:///g/{fontstack}/{range}.pbf',
        overlays: [overlay]);
    final layers = (built.style['layers'] as List).cast<Map>();
    final vis = {for (final l in layers.where((l) => '${l['id']}'.startsWith('basemap-'))) l['id']: (l['layout'] as Map)['visibility']};
    // custom needs a URL; terrain (hillshade) and topo need nothing
    expect(vis, {'basemap-osm': 'none', 'basemap-s2': 'visible', 'basemap-terrain': 'none', 'basemap-topo': 'none'});
    final ids = layers.map((l) => '${l['id']}').toList();
    expect(ids.indexOf('u-gps-dot'), ids.length - 1, reason: 'GPS dot drawn on top');
    expect(ids.indexOf('u-ann-point'), greaterThan(ids.indexOf('basemap-s2')));
    final terrain = (built.style['sources'] as Map)['src-basemap-terrain'] as Map;
    expect(terrain['type'], 'raster-dem');
    expect(terrain['encoding'], 'terrarium');
    final off = basemapCatalogue(const BasemapSettings(offline: [OfflineBasemap(id: 'a1', name: 'Site', path: '/x/tiles.mbtiles', maxZoom: 17)]));
    final ob = off.firstWhere((b) => b.id == 'offline-a1');
    expect(ob.url, 'mbtiles:///x/tiles.mbtiles');
    expect(ob.online, isFalse);
    expect(ob.host, isNull);
    expect(built.style['glyphs'], startsWith('file:///'));
    // only usable basemaps are listed: no key-based provider, custom only once a valid URL is set
    expect(basemaps.every((b) => b.available), isTrue);
    expect(basemaps.any((b) => b.id == 'custom'), isFalse);
    final custom = basemapCatalogue(const BasemapSettings(customUrl: 'https://t.example/{z}/{x}/{y}.png'));
    expect(custom.firstWhere((b) => b.id == 'custom').tiles, 'https://t.example/{z}/{x}/{y}.png');
  });

  test('layer opacity fades every layer of an imported file, on the map and for print', () {
    final dir = Directory.systemTemp.createTempSync('ovl');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/data.geojson').writeAsStringSync('{"type":"FeatureCollection","features":[]}');
    final o = OverlayItem(dir.path, {'id': 'o1', 'name': 'x', 'kind': 'vector'});
    Map paint(BuiltStyle b, String id) => ((b.style['layers'] as List).firstWhere((l) => l['id'] == id) as Map)['paint'] as Map;
    final b = buildProjectStyle(basemaps: const [], activeBasemap: '', glyphs: 'g', overlays: [o], opacity: {'o1': 0.5});
    expect(paint(b, 'ovl-o1-fill')['fill-opacity'], closeTo(0.1, 1e-9), reason: 'its own 0.2, halved');
    expect(paint(b, 'ovl-o1-line')['line-opacity'], 0.5);
    expect(paint(b, 'ovl-o1-point')['circle-stroke-opacity'], 0.5);
    expect(paint(b, 'ovl-o1-label')['text-opacity'], 0.5);
    // the live map is changed from the values at 100 %, not from the faded ones
    final live = fadedPaint(b, 'o1', 0.25);
    expect(live['ovl-o1-fill']!.$1, 'fill');
    expect(live['ovl-o1-fill']!.$2['fill-opacity'], closeTo(0.05, 1e-9));
    expect(live['ovl-o1-point']!.$2, {'circle-opacity': 0.25, 'circle-stroke-opacity': 0.25});
    final full = buildProjectStyle(basemaps: const [], activeBasemap: '', glyphs: 'g', overlays: [o]);
    expect(paint(full, 'ovl-o1-line').containsKey('line-opacity'), isFalse, reason: 'untouched at 100 %');
  });

  test('drawing order: as set in the layer panel, new imports on top', () {
    OverlayItem item(String id, [int? order]) => OverlayItem('/x', {'id': id, 'name': id, 'kind': 'vector', 'draw_order': ?order});
    expect(inDrawingOrder([item('new'), item('b', 1), item('a', 0), item('newer')]).map((o) => o.id), ['a', 'b', 'new', 'newer']);
  });

  test('reference layers: off by default, above or below the project as chosen', () {
    final o = OverlayItem('/x', {'id': 'o1', 'name': 'o1', 'kind': 'vector'});
    final b = buildProjectStyle(basemaps: const [], activeBasemap: '', glyphs: 'g', overlays: [o], reference: true,
        refOn: ['roads-major'], refBelow: ['rivers-major']);
    final layers = (b.style['layers'] as List).cast<Map>();
    final ids = layers.map((l) => '${l['id']}').toList();
    expect(ids.indexOf('ref-roads-major'), greaterThan(ids.indexOf(kBelowMapsAnchor)), reason: 'above project data');
    expect(ids.indexOf('ref-roads-major'), lessThan(ids.indexOf('u-ann-fill')), reason: 'below my drawings');
    expect(ids.indexOf('ref-rivers-major'), allOf(greaterThan(ids.indexOf(kBelowMapsAnchor)), lessThan(ids.indexOf('ref-roads-major-casing'))),
        reason: 'moved below: right above the PDF maps, under project data');
    String vis(String id) => (layers.firstWhere((l) => l['id'] == id)['layout'] as Map)['visibility'] as String;
    expect(vis('ref-roads-major'), 'visible');
    expect(vis('ref-roads-minor'), 'none');
    expect(b.mapLayerIds[refKey('roads-major')], ['ref-roads-major-casing', 'ref-roads-major']);
    // MapLibre drops a layer whose zoom expression is not the top-level interpolate
    for (final l in layers.where((l) => '${l['id']}'.startsWith('ref-'))) {
      expect(((l['paint'] as Map)['line-width'] as List).first, 'interpolate', reason: '${l['id']}');
    }
    expect(buildProjectStyle(basemaps: const [], activeBasemap: '', glyphs: 'g').mapLayerIds.containsKey(refKey('roads-major')), isFalse);
  });
}
