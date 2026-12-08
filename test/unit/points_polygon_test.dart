import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/geo/geodesy.dart';
import 'package:wanomaps_viewer/geo/points_polygon.dart';

void main() {
  // a 100 m × 100 m box near the equator, corners captured out of order, plus a mid-edge point
  const box = [
    [117.0, -0.5],
    [117.0009, -0.5009],
    [117.0009, -0.5],
    [117.0, -0.5009],
    [117.00045, -0.5],
  ];

  test('box corners in any order make the box; the stray point far away is left out', () {
    final r = polygonFromPoints([...box, [117.02, -0.49]])!;
    expect(r.excluded, [5]);
    expect(r.ring, hasLength(4), reason: 'the mid-edge point is not a corner');
    expect(ringArea(r.ring), closeTo(100 * 100, 300));
  });

  test('capture order kept on request; too few points → null', () {
    final r = polygonFromPoints(box.sublist(0, 4), byTime: true)!;
    expect(r.ring.first, box[0]);
    expect(r.ring[1], box[1]);
    expect(polygonFromPoints(box.sublist(0, 2)), isNull);
    expect(polygonFromPoints([[117.0, -0.5], [117.001, -0.5], [117.002, -0.5]]), isNull, reason: 'one straight line');
  });
}
