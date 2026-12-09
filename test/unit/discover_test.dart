import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/pdf/geopdf.dart';
import 'package:wanomaps_viewer/discover/discover.dart';

void main() {
  DiscoverMap m(String id, List<double> bbox) => DiscoverMap({'id': id, 'title': 'Peta $id', 'region': 'Kalimantan Timur', 'kind': 'Administrasi', 'file': '$id.pdf', 'bbox': bbox});
  final province = m('kaltim', [113.8, -2.6, 119.2, 2.7]);
  final bontang = m('bontang', [117.35, 0.05, 117.6, 0.25]);
  final paser = m('paser', [115.4, -2.5, 116.6, -1.0]);

  test('standing in Bontang: the Bontang map first, then the province, then the rest by distance', () {
    expect(nearestFirst([paser, province, bontang], 117.5, 0.13).map((x) => x.id), ['bontang', 'kaltim', 'paser']);
    expect(nearestFirst([paser, bontang], null, null).map((x) => x.id), ['paser', 'bontang'], reason: 'no GPS: catalogue order');
  });

  test('search matches every word, any case', () {
    expect(bontang.matches('peta BONTANG'), isTrue);
    expect(bontang.matches('bontang paser'), isFalse);
  });

  test('catalogue: every map has a thumbnail, a download size, and an outline that knows where you are', () {
    final cat = jsonDecode(File('assets/discover/catalog.json').readAsStringSync()) as Map;
    final maps = [for (final j in cat['maps'] as List) DiscoverMap((j as Map).cast<String, dynamic>())];
    for (final m in maps) {
      expect(File(m.thumb!).existsSync(), isTrue, reason: m.id);
      expect(m.size, greaterThan(100000), reason: m.id);
      expect(m.url, endsWith('/discover/${m.fileName}'));
    }
    DiscoverMap byId(String id) => maps.firstWhere((m) => m.id == id);
    // Sangatta is in Kutai Timur, inside Berau's map frame but not inside Berau
    expect(byId('kab-kutai-timur').contains(117.53, 0.50), isTrue);
    expect(byId('kab-berau').contains(117.53, 0.50), isFalse);
    expect(nearestFirst(maps.where((m) => m.kind == 'Administrasi').toList(), 117.53, 0.50).first.id, 'kab-kutai-timur');
  });

  // The PDFs are hosted, not bundled: check them where the export script writes them, when present.
  final out = Directory('../discover-maps/out');
  test('exported Discover PDFs are georeferenced on the map frame and match the catalogue', () {
    final cat = jsonDecode(File('assets/discover/catalog.json').readAsStringSync()) as Map;
    for (final j in cat['maps'] as List) {
      final m = DiscoverMap((j as Map).cast<String, dynamic>());
      final f = File('${out.path}/${m.fileName}');
      expect(f.lengthSync(), m.size, reason: m.id);
      final vp = readGeoPdf(f.readAsBytesSync()).primary;
      expect(vp, isNotNull, reason: m.id);
      final lons = [for (final c in vp!.corners) c[0]], lats = [for (final c in vp.corners) c[1]];
      final got = [lons.reduce((a, b) => a < b ? a : b), lats.reduce((a, b) => a < b ? a : b), lons.reduce((a, b) => a > b ? a : b), lats.reduce((a, b) => a > b ? a : b)];
      for (var k = 0; k < 4; k++) {
        expect(got[k], closeTo(m.bbox[k], 0.02), reason: '${m.id} bbox[$k]');
      }
    }
  }, skip: out.existsSync() ? false : 'export folder not present');
}
