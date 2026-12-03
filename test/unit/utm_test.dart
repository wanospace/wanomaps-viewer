import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/geo/geodesy.dart';
import 'package:wanomaps_viewer/geo/utm.dart';
import 'package:wanomaps_viewer/map/style_builder.dart';

void main() {
  // Block label points from a real plantation project: X_UTM / Y_UTM attributes (EPSG:32650) next to
  // the WGS 84 geometry that QGIS reprojected on export.
  const samples = [
    (542624.29, 82178.69, 117.38308292135054, 0.7434792349801959),
    (541641.18, 79754.62, 117.37424560317491, 0.7215491705660656),
    (541437.37, 85416.64, 117.37241817712238, 0.7727742070995742),
  ];

  test('UTM → WGS 84 matches QGIS/PROJ to well under a metre', () {
    for (final (e, n, lon, lat) in samples) {
      final ll = utmToLonLat(50, true, e, n);
      expect(distance(ll, [lon, lat]), lessThan(0.5));
    }
  });

  test('WGS 84 → UTM round trip', () {
    for (final (e, n, lon, lat) in samples) {
      final u = lonLatToUtm(lon, lat);
      expect(u.zone, 50);
      expect(u.north, isTrue);
      expect((u.easting - e).abs(), lessThan(0.5));
      expect((u.northing - n).abs(), lessThan(0.5));
    }
    // southern hemisphere uses the 10 000 km false northing
    final s = lonLatToUtm(117.1456, -0.5123);
    expect(s.north, isFalse);
    final back = utmToLonLat(s.zone, false, s.easting, s.northing);
    expect(distance(back, [117.1456, -0.5123]), lessThan(0.01));
  });

  test('typed UTM coordinates', () {
    final p = parseCoordinate('50N 542624.29 82178.69')!;
    expect(distance(p, [117.38308292135054, 0.7434792349801959]), lessThan(0.5));
    expect(parseCoordinate('50 N 542624, 82179'), isNotNull);
    expect(parseCoordinate('50n 542624mE 82179mN'), isNotNull);
    // band letter M = south of the equator
    final m = parseCoordinate('50M 515000 9943000')!;
    expect(m[1], closeTo(-0.5157, 0.001));
    expect(parseCoordinate('50S 515000 9943000')![1], lessThan(0));
    // not UTM: easting out of range, missing letter
    expect(parseUtm('50N 5000 82178'), isNull);
    expect(parseUtm('50 542624 82178'), isNull);
    // plain degrees still work
    expect(parseCoordinate('-0.5, 117.1'), [117.1, -0.5]);
  });

  test('formatPosition', () {
    expect(formatPosition(117.38308292135054, 0.7434792349801959, 'utm'), '50N 542624 82179');
    expect(formatPosition(117.1, -0.5, 'dd'), '-0.500000, 117.100000');
  });

  test('labels made for print are raised to a readable size', () {
    expect(readableLabelSize(7.33, 1.0), 10);
    expect(readableLabelSize(7.33, 1.25), 12.5);
    expect(readableLabelSize(16, 1.25), 20);
    expect(readableLabelSize(null, 1.0), 12);
  });
}
