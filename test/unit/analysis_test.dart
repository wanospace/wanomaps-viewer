import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/intel/analysis.dart';
import 'package:wanomaps_viewer/intel/dataset.dart';

Map<String, Object?> hotspot(double lon, double lat, DateTime t, {String conf = 'nominal'}) => {
      'type': 'Feature',
      'properties': {'lon': lon, 'lat': lat, 'ms': t.millisecondsSinceEpoch, 'conf': conf},
      'geometry': {'type': 'Point', 'coordinates': [lon, lat]},
    };

// a 0.01° (~1.1 km) square block near the equator
const block = [
  [
    [117.0, 0.0],
    [117.01, 0.0],
    [117.01, 0.01],
    [117.0, 0.01],
    [117.0, 0.0],
  ]
];

void main() {
  group('dailyCounts', () {
    test('every local day of the window is present, empty days count 0', () {
      final now = DateTime(2026, 12, 5, 9);
      final f = [
        hotspot(117, 0, DateTime(2026, 12, 5, 2)),
        hotspot(117, 0, DateTime(2026, 12, 5, 3)),
        hotspot(117, 0, DateTime(2026, 12, 2, 23, 59)),
        hotspot(117, 0, DateTime(2026, 11, 20)), // outside the window
      ];
      final d = dailyCounts(f, const Duration(days: 7), now);
      expect(d.first.day, DateTime(2026, 11, 28));
      expect(d.last.day, DateTime(2026, 12, 5));
      expect(d.length, 8);
      expect(d.last.count, 2);
      expect(d.firstWhere((e) => e.day == DateTime(2026, 12, 2)).count, 1);
      expect(d.where((e) => e.count == 0).length, 6);
    });

    test('24 h window over midnight gives two days', () {
      final d = dailyCounts(const [], const Duration(hours: 24), DateTime(2026, 12, 5, 9));
      expect(d.map((e) => e.day), [DateTime(2026, 12, 4), DateTime(2026, 12, 5)]);
    });
  });

  test('confidenceCounts', () {
    final t = DateTime(2026);
    expect(confidenceCounts([hotspot(0, 0, t, conf: 'high'), hotspot(0, 0, t), hotspot(0, 0, t)]), {'high': 1, 'nominal': 2});
  });

  group('fire exposure', () {
    test('inside, within 1 km and within 5 km are cumulative', () {
      final t = DateTime(2026);
      final f = [
        hotspot(117.005, 0.005, t), // inside
        hotspot(117.015, 0.005, t), // 0.005° east of the edge ≈ 557 m
        hotspot(117.04, 0.005, t), // 0.03° ≈ 3.34 km
        hotspot(117.2, 0.005, t), // ≈ 21 km, outside the search box
      ];
      final e = fireExposure('Polygon', block, f);
      expect(e.inside, 1);
      expect(e.within1km, 2);
      expect(e.within5km, 3);
      expect(e.nearestM, 0);
    });

    test('nearest distance to an edge outside the polygon', () {
      final e = fireExposure('Polygon', block, [hotspot(117.015, 0.005, DateTime(2026))]);
      expect(e.inside, 0);
      expect(e.nearestM, closeTo(556.6, 0.5)); // 0.005° of longitude at the equator on WGS 84 (111 319.5 m/°)
    });

    test('north–south distance uses the meridian radius (a sphere is 0.6 % off here)', () {
      final e = fireExposure('Polygon', block, [hotspot(117.005, 0.015, DateTime(2026))]);
      expect(e.nearestM, closeTo(552.9, 0.5)); // 0.005° of latitude at the equator: 110 574 m/°
    });
  });

  group('gridStats', () {
    // 4×4 grid of 0.05° cells starting at 117.0 E, 0.2 N; values 0..15, normal = 10 everywhere
    final g = RasterGrid(
      west: 117.0,
      north: 0.2,
      cell: 0.05,
      width: 4,
      height: 4,
      values: Float32List.fromList([for (var i = 0; i < 16; i++) i.toDouble()]),
      normal: Float32List.fromList(List.filled(16, 10)),
    );

    test('cells whose centre is inside are averaged; percent of normal', () {
      // covers the centres of cells (row 1..2, col 1..2) = values 5, 6, 9, 10
      const poly = [
        [
          [117.05, 0.05],
          [117.15, 0.05],
          [117.15, 0.15],
          [117.05, 0.15],
          [117.05, 0.05],
        ]
      ];
      final s = gridStats('Polygon', poly, g)!;
      expect(s.cells, 4);
      expect(s.mean, 7.5);
      expect(s.min, 5);
      expect(s.max, 10);
      expect(s.percentOfNormal, 75);
      expect(s.atCentreOnly, isFalse);
    });

    test('a block smaller than one cell gets the cell under its centre', () {
      final s = gridStats('Polygon', [
        [
          [117.06, 0.06],
          [117.07, 0.06],
          [117.07, 0.07],
          [117.06, 0.07],
          [117.06, 0.06],
        ]
      ], g)!;
      expect(s.atCentreOnly, isTrue);
      expect(s.mean, 9); // lat 0.065 → row 2, lon 117.065 → column 1 → index 2 × 4 + 1
    });
  });

  group('terrain', () {
    test('slope of a known plane: 10 m rise over 100 m east is 5.71°', () {
      expect(slopeDegrees(100, 110, 100, 100), closeTo(5.7106, 1e-3));
      expect(slopeDegrees(100, 100, 100, 100), 0);
    });

    test('terrainStats leaves out missing heights', () {
      final s = terrainStats([(10, 10, 20), (null, null, null), (30, 30, 30)], 10)!;
      expect(s.samples, 2);
      expect(s.min, 10);
      expect(s.max, 30);
      expect(s.mean, 20);
      expect(s.maxSlope, closeTo(45, 1e-9));
      expect(terrainStats([(null, null, null)], 10), isNull);
    });

    test('sample points lie inside the polygon', () {
      final pts = samplePoints('Polygon', block, max: 16);
      expect(pts.length, 16);
      for (final p in pts) {
        expect(p[0], inInclusiveRange(117.0, 117.01));
        expect(p[1], inInclusiveRange(0.0, 0.01));
      }
    });

    test('offsetMetres moves about 1 km', () {
      final p = offsetMetres([117, 0], 1000, 1000);
      expect((p[0] - 117) * 111319.5, closeTo(1000, 1)); // WGS 84 at the equator
      expect(p[1] * 110574.3, closeTo(1000, 1));
    });
  });
}
