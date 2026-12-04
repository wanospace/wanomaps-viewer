import 'package:test/test.dart';
import 'package:wanomaps_viewer/map/map_target.dart';
import 'package:wanomaps_viewer/map/tools.dart';
import 'package:wanomaps_viewer/online/online.dart';

void main() {
  test('measure distance: segments, total, undo, vertex move/delete', () {
    final t = ToolController()..start(ToolMode.measureLine);
    expect(t.canFinish, isFalse);
    t.add([106.80, -6.20]);
    t.add([106.81, -6.20]);
    t.add([106.81, -6.21]);
    expect(t.segments.length, 2);
    expect(t.length, closeTo(t.segments[0] + t.segments[1], 1e-6));
    expect(t.segments[0], closeTo(1107, 5)); // 0.01° of longitude at 6.2°S ≈ 1.107 km
    final labels = (t.vertexFeatures()['features'] as List).where((f) => ((f as Map)['properties'] as Map).containsKey('seg'));
    expect(labels.length, 2);
    t.undo();
    expect(t.points.length, 2);
    t.select(0);
    t.moveSelected([106.79, -6.20]);
    expect(t.points.first, [106.79, -6.20]);
    expect(t.selected, isNull); // a move ends the selection
    t.select(0);
    t.deleteSelected();
    expect(t.points.length, 1);
    t.undo();
    expect(t.points.length, 2);
  });

  test('measure area: polygon closes; area and perimeter', () {
    final t = ToolController()..start(ToolMode.measureArea);
    for (final p in [[0.0, 0.0], [0.01, 0.0], [0.01, 0.01], [0.0, 0.01]]) {
      t.add(p);
    }
    expect(t.canFinish, isTrue);
    expect(t.area, closeTo(1230907, 100)); // 1113.19 m × 1105.74 m on the ellipsoid at the equator
    expect(t.closingSegment, greaterThan(1000));
    final g = ((t.toolFeatures()['features'] as List).single as Map)['geometry'] as Map;
    expect(g['type'], 'Polygon');
    expect(((g['coordinates'] as List).single as List).length, 5);
  });

  test('draw point keeps a single vertex; insert after selected vertex', () {
    final p = ToolController()..start(ToolMode.drawPoint);
    p.add([1, 1]);
    p.add([2, 2]);
    expect(p.points, [[2, 2]]);
    final l = ToolController()..start(ToolMode.drawLine);
    l.add([0, 0]);
    l.add([2, 0]);
    l.select(0);
    l.add([1, 0]);
    expect(l.points, [[0, 0], [1, 0], [2, 0]]);
  });

  test('polyline6 decoding (Valhalla)', () {
    // encodes (lat, lon) = (38.5, -120.2), (40.7, -120.95), (43.252, -126.453) with precision 6
    final pts = decodePolyline6('_izlhA~rlgdF_{geC~ywl@_kwzCn`{nI');
    expect(pts.length, 3);
    expect(pts[0][0], closeTo(-120.2, 1e-6));
    expect(pts[0][1], closeTo(38.5, 1e-6));
    expect(pts[2][1], closeTo(43.252, 1e-6));
  });

  test('geometry bounds', () {
    expect(geometryBounds({'type': 'Point', 'coordinates': [1.0, 2.0]}), [1.0, 2.0, 1.0, 2.0]);
    expect(
        geometryBounds({
          'type': 'Polygon',
          'coordinates': [
            [[0, 0], [3, -1], [2, 4], [0, 0]]
          ]
        }),
        [0, -1, 3, 4]);
    expect(geometryBounds({'type': 'Point', 'coordinates': []}), isNull);
  });
}
