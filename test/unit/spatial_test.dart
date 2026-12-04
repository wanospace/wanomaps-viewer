import 'package:test/test.dart';
import 'package:wanomaps_viewer/geo/geodesy.dart';

void main() {
  // 0.01° squares near Samarinda, closed rings as GeoJSON writes them
  List<List<double>> square(double lon, double lat, double d) => [
        [lon, lat], [lon + d, lat], [lon + d, lat + d], [lon, lat + d], [lon, lat],
      ];
  final outer = square(117.0, -0.5, 0.01);
  final hole = square(117.004, -0.496, 0.002);

  group('polygon area and perimeter', () {
    test('a hole is subtracted from the area and added to the perimeter', () {
      final m = polygonMeasure('Polygon', [outer, hole])!;
      expect(m.area, closeTo(ringArea(outer) - ringArea(hole), 1e-6));
      expect(m.area, closeTo(ringArea(outer) * 0.96, 1), reason: 'a 0.002° hole is 4 % of a 0.01° square');
      expect(m.perimeter, closeTo(perimeter(outer) + perimeter(hole), 1e-6));
      // ellipsoid near the equator: 0.01° lon ≈ 1113.19 m, 0.01° lat ≈ 1105.74 m
      expect(ringArea(outer) / 10000, closeTo(123.09, 0.02), reason: "1113.19 m × 1105.74 m on the ellipsoid");
    });

    test('a multipolygon adds its parts', () {
      final other = square(117.1, -0.5, 0.01);
      final m = polygonMeasure('MultiPolygon', [
        [outer],
        [other],
      ])!;
      expect(m.area, closeTo(ringArea(outer) + ringArea(other), 1e-6));
    });

    test('points and lines have no area', () {
      expect(polygonMeasure('Point', [117.0, -0.5]), isNull);
      expect(polygonMeasure('LineString', outer), isNull);
    });
  });
}
