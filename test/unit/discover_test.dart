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

  test('every bundled Discover map exists, is georeferenced, and its map frame matches the catalogue', () {
    final cat = jsonDecode(File('assets/discover/catalog.json').readAsStringSync()) as Map;
    for (final j in cat['maps'] as List) {
      final m = DiscoverMap((j as Map).cast<String, dynamic>());
      final vp = readGeoPdf(File(m.file).readAsBytesSync()).primary;
      expect(vp, isNotNull, reason: m.id);
      final lons = [for (final c in vp!.corners) c[0]], lats = [for (final c in vp.corners) c[1]];
      final got = [lons.reduce((a, b) => a < b ? a : b), lats.reduce((a, b) => a < b ? a : b), lons.reduce((a, b) => a > b ? a : b), lats.reduce((a, b) => a > b ? a : b)];
      for (var k = 0; k < 4; k++) {
        expect(got[k], closeTo(m.bbox[k], 0.02), reason: '${m.id} bbox[$k]');
      }
      expect(File(m.thumb!).existsSync(), isTrue);
    }
  });
}
