import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wanomaps_viewer/wmp/gpkg_geometry.dart';
import 'package:wanomaps_viewer/wmp/style_translator.dart';
import 'package:wanomaps_viewer/wmp/wmp_color.dart';
import 'package:wanomaps_viewer/wmp/wmp_issue.dart';
import 'package:wanomaps_viewer/wmp/wmp_manifest.dart';
import 'package:wanomaps_viewer/wmp/wmp_version.dart';

/// Build a GeoPackage blob: header (little endian, no envelope unless [envelope]) + WKB.
Uint8List gpkg(List<int> wkb, {bool empty = false, bool envelope = false}) {
  final b = BytesBuilder();
  b.add([0x47, 0x50, 0, (empty ? 0x10 : 0) | (envelope ? 0x02 : 0) | 0x01]);
  b.add((ByteData(4)..setInt32(0, 4326, Endian.little)).buffer.asUint8List());
  if (envelope) b.add(Uint8List(32));
  b.add(wkb);
  return b.toBytes();
}

List<int> u32(int v) => (ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List();
List<int> f64(double v) => (ByteData(8)..setFloat64(0, v, Endian.little)).buffer.asUint8List();
List<int> wkbPoint(double x, double y, {int code = 1, double? z}) =>
    [1, ...u32(code), ...f64(x), ...f64(y), if (z != null) ...f64(z)];

void main() {
  group('version & paths', () {
    test('compatibility', () {
      expect(checkCompatible('0.1.0'), VersionCompat.same);
      expect(checkCompatible('0.3.2'), VersionCompat.newerMinor);
      expect(checkCompatible('1.0.0'), VersionCompat.unsupported);
      expect(checkCompatible('x'), VersionCompat.unsupported);
    });
    test('zip-slip guard', () {
      for (final good in ['data/vectors.gpkg', 'a']) {
        expect(isSafeEntryPath(good), isTrue, reason: good);
      }
      for (final bad in ['/etc/x', '../x', 'a/../../b', 'C:/x', r'a\b', '', 'a//b', null]) {
        expect(isSafeEntryPath(bad), isFalse, reason: '$bad');
      }
    });
    test('table name', () => expect(tableNameFor('0c9f0000-0000-4000-8000-000000000001'), 'l_0c9f0000000040008000000000000001'));
  });

  group('colours', () {
    test('RRGGBBAA alpha last → ARGB', () {
      expect(parseWmpColor('#2E7D3280'), 0x802E7D32);
      expect(parseWmpColor('#FF0000'), 0xFFFF0000);
      expect(parseWmpColor('red'), isNull);
      expect(wmpColorToRgba('#2E7D3280'), 'rgba(46,125,50,0.502)');
      expect(wmpColorToRgba('#000000', opacity: 0.5), 'rgba(0,0,0,0.5)');
    });
  });

  group('GeoPackage geometry', () {
    test('point, with and without envelope, Z dropped', () {
      expect(parseGpkgGeometry(gpkg(wkbPoint(110.5, -7.2))).toGeoJson(), {'type': 'Point', 'coordinates': [110.5, -7.2]});
      expect(parseGpkgGeometry(gpkg(wkbPoint(1, 2), envelope: true)).coordinates, [1.0, 2.0]);
      expect(parseGpkgGeometry(gpkg(wkbPoint(1, 2, code: 1001, z: 9))).coordinates, [1.0, 2.0]);
    });
    test('empty flag and null blob', () {
      expect(parseGpkgGeometry(gpkg(wkbPoint(0, 0), empty: true)).isEmpty, isTrue);
      expect(parseGpkgGeometry(null).isEmpty, isTrue);
    });
    test('multipolygon', () {
      List<int> ring(List<List<double>> pts) => [...u32(pts.length), for (final p in pts) ...[...f64(p[0]), ...f64(p[1])]];
      final poly = [1, ...u32(3), ...u32(1), ...ring([[0, 0], [1, 0], [1, 1], [0, 0]])];
      final multi = [1, ...u32(6), ...u32(2), ...poly, ...poly];
      final g = parseGpkgGeometry(gpkg(multi));
      expect(g.type, 'MultiPolygon');
      expect(g.vertexCount, 8);
      expect((g.coordinates as List).length, 2);
    });
    test('malformed input throws WmpException', () {
      expect(() => parseGpkgGeometry(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9])), throwsA(isA<WmpException>()));
      expect(() => parseGpkgGeometry(gpkg([1, ...u32(1), 0, 0])), throwsA(isA<WmpException>()));
    });
  });

  group('style translation', () {
    final layer = WmpLayer(uid: 'u1', name: 'Permits', kind: 'vector', visible: true, geometryType: 'polygon', styleId: 's');
    test('filters', () {
      expect(translateFilter(['==', 'type', 'OP']), ['==', ['to-string', ['get', 'type']], 'OP']);
      expect(translateFilter(['>=', 'area', 50]), ['>=', ['to-number', ['get', 'area']], 50]);
      expect(translateFilter(['!has', 'x']), ['==', ['get', 'x'], null]);
      expect(translateFilter(['none', ['in', 'a', [1, 2]]]).first, '!');
    });
    test('categorized polygon → fill + outline per class, default excludes listed values', () {
      final t = translateLayerStyle(layer: layer, sourceId: 'src', styles: {
        'symbols': {
          'a': {'type': 'fill', 'fill': '#FF000080', 'stroke': '#000000', 'stroke_width': 1},
          'b': {'type': 'fill', 'fill': '#00FF00', 'stroke': '#000000', 'stroke_width': 0},
        },
        'styles': {
          's': {'renderer': 'categorized', 'field': 'type', 'opacity': 1, 'classes': [
            {'value': 'OP', 'label': 'Op', 'symbol': 'a'}], 'default': {'label': 'Other', 'symbol': 'b'}}
        },
      });
      expect(t.classes.length, 2);
      expect(t.layers.map((l) => l['type']), ['fill', 'line', 'fill']);
      expect(t.layers.first['filter'], ['==', ['to-string', ['get', 'type']], 'OP']);
      expect((t.layers.last['filter'] as List).first, '!');
      expect((t.layers.first['paint'] as Map)['fill-color'], 'rgba(255,0,0,0.502)');
    });
    test('missing style is reported, not silent', () {
      final t = translateLayerStyle(layer: layer, sourceId: 'src', styles: const {});
      expect(t.notes, isNotEmpty);
      expect(t.layers, isNotEmpty);
    });
  });
}
