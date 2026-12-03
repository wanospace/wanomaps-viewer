import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:wanomaps_viewer/pdf/geopdf.dart';

void main() {
  final dir = 'test/fixtures/pdf';
  final expected = jsonDecode(File('$dir/expected.json').readAsStringSync()) as Map<String, dynamic>;
  void close(List<double> got, List<dynamic> want, {double tol = 2e-5}) {
    expect((got[0] - (want[0] as num)).abs(), lessThan(tol), reason: 'lon $got vs $want');
    expect((got[1] - (want[1] as num)).abs(), lessThan(tol), reason: 'lat $got vs $want');
  }

  test('GDAL ISO 32000 GeoPDF: viewport corners match GDAL', () {
    final info = readGeoPdf(File('$dir/geo_gdal.pdf').readAsBytesSync());
    expect(info.isGeo, isTrue);
    final vp = info.primary!;
    final want = expected['geo_gdal.pdf'] as List;
    for (var k = 0; k < 4; k++) {
      close(vp.corners[k], want[k] as List);
    }
  });

  test('QGIS layout GeoPDF: map frame corners match the map item extent', () {
    final info = readGeoPdf(File('$dir/geo_layout.pdf').readAsBytesSync());
    expect(info.isGeo, isTrue);
    final vp = info.primary!;
    const mm = 72 / 25.4;
    final h = vp.mediaBox[3] - vp.mediaBox[1];
    // map item at 20 mm / 20 mm from the top-left, 200 × 150 mm
    final frame = [
      vp.lonLatAtPdf(20 * mm, h - 20 * mm),
      vp.lonLatAtPdf(220 * mm, h - 20 * mm),
      vp.lonLatAtPdf(220 * mm, h - 170 * mm),
      vp.lonLatAtPdf(20 * mm, h - 170 * mm),
    ];
    final want = expected['geo_layout.pdf'] as List;
    for (var k = 0; k < 4; k++) {
      close(frame[k], want[k] as List, tol: 1e-4);
    }
  });

  test('plain PDF is not georeferenced', () {
    final info = readGeoPdf(File('$dir/plain.pdf').readAsBytesSync());
    expect(info.isGeo, isFalse);
    expect(info.pageCount, 1);
  });

  test('non-PDF bytes are rejected', () {
    expect(() => readGeoPdf(utf8.encode('hello world')), throwsFormatException);
  });
}
