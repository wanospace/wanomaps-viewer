import 'package:test/test.dart';
import 'package:wanomaps_viewer/geo/geodesy.dart';
import 'package:wanomaps_viewer/geo/spatial.dart';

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

  group('point in polygon', () {
    test('inside, in a hole, outside', () {
      expect(pointInPolygon([117.002, -0.498], 'Polygon', [outer, hole]), isTrue);
      expect(pointInPolygon([117.005, -0.495], 'Polygon', [outer, hole]), isFalse, reason: 'in the hole');
      expect(pointInPolygon([117.02, -0.495], 'Polygon', [outer, hole]), isFalse);
    });

    test('an unclosed ring and a multipolygon', () {
      expect(pointInPolygon([117.005, -0.495], 'Polygon', [outer.sublist(0, 4)]), isTrue);
      final multi = [
        [outer],
        [square(117.1, -0.5, 0.01)],
      ];
      expect(pointInPolygon([117.105, -0.495], 'MultiPolygon', multi), isTrue);
      expect(pointInPolygon([117.05, -0.495], 'MultiPolygon', multi), isFalse, reason: 'between the parts');
      expect(pointInPolygon([117.005, -0.495], 'Point', [117.005, -0.495]), isFalse);
    });

    test('summary', () {
      expect(summarizeInside([]), '0');
      expect(summarizeInside(['A', 'B', 'C'], show: 2), '3 · A, B, …');
    });
  });

  group('geometry problems', () {
    test('a valid polygon with a hole has none', () {
      expect(geometryProblems('Polygon', [outer, hole]), isEmpty);
      expect(geometryProblems('Polygon', [outer.sublist(0, 4)]), isEmpty, reason: 'open ring');
    });

    test('a bow tie crosses itself', () {
      final bowTie = [[0.0, 0.0], [1.0, 1.0], [1.0, 0.0], [0.0, 1.0], [0.0, 0.0]];
      expect(geometryProblems('Polygon', [bowTie]), {'Edges cross'});
      expect(geometryProblems('MultiPolygon', [[outer], [bowTie]]), {'Edges cross'});
    });

    test('a ring touching itself at a vertex is reported, as GEOS does', () {
      final touch = [[0.0, 0.0], [2.0, 0.0], [1.0, 1.0], [2.0, 2.0], [0.0, 2.0], [1.0, 1.0]];
      expect(geometryProblems('Polygon', [touch]), {'Edges cross'});
    });

    test('too few points, repeated points ignored', () {
      expect(geometryProblems('Polygon', [[[0.0, 0.0], [1.0, 1.0], [1.0, 1.0], [0.0, 0.0]]]), {'Ring with fewer than 3 points'});
      expect(geometryProblems('Polygon', [[[0.0, 0.0], [1.0, 0.0], [1.0, 0.0], [1.0, 1.0]]]), isEmpty);
    });
  });

  group('overlap area', () {
    final a = ringArea(outer);
    test('half, inside, apart, side by side, identical', () {
      expect(overlapArea('Polygon', [outer], 'Polygon', [square(117.005, -0.5, 0.01)]), closeTo(a / 2, a * 1e-4));
      expect(overlapArea('Polygon', [hole], 'Polygon', [outer]), closeTo(ringArea(hole), 1e-3));
      expect(overlapArea('Polygon', [outer], 'Polygon', [hole]), closeTo(ringArea(hole), 1e-3), reason: 'symmetric');
      expect(overlapArea('Polygon', [outer], 'Polygon', [square(117.1, -0.5, 0.01)]), 0);
      expect(overlapArea('Polygon', [outer], 'Polygon', [square(117.01, -0.5, 0.01)]), closeTo(0, 1e-3), reason: 'shared edge only');
      expect(overlapArea('Polygon', [outer], 'Polygon', [outer]), closeTo(a, 1e-3), reason: 'every edge shared');
      expect(overlapArea('Polygon', [outer], 'Polygon', [outer.reversed.toList()]), closeTo(a, 1e-3), reason: 'orientation does not matter');
    });

    test('holes and multipolygons', () {
      expect(overlapArea('Polygon', [outer, hole], 'Polygon', [outer]), closeTo(a - ringArea(hole), 1e-3));
      final half = square(117.005, -0.5, 0.01);
      expect(overlapArea('MultiPolygon', [[outer], [square(117.1, -0.5, 0.01)]], 'Polygon', [half]), closeTo(a / 2, a * 1e-4));
      expect(overlapArea('Point', [117.0, -0.5], 'Polygon', [outer]), isNull);
    });

    test('a boundary digitised twice, about 1 mm apart', () {
      // B follows A's west edge with small wiggles, as when a block is traced from a permit polygon
      final b = [[117.0 + 1e-8, -0.5 - 0.001], [117.02, -0.501], [117.02, -0.48], [117.0 - 1e-8, -0.48], [117.0 + 1e-8, -0.495], [117.0 - 1e-8, -0.492]];
      final got = overlapArea('Polygon', [outer], 'Polygon', [b])!;
      expect(got, closeTo(a, 0.5), reason: 'the slivers are a few square centimetres, not a stray loop');
    });

    test('a triangle across a square', () {
      // triangle with its tip in the square's centre and its base outside: a quarter of the square
      final tri = [[117.005, -0.495], [117.02, -0.51], [117.02, -0.48]];
      final got = overlapArea('Polygon', [outer], 'Polygon', [tri])!;
      expect(got, closeTo(a / 4, a * 1e-3));
    });
  });
}
