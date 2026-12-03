import 'package:flutter/foundation.dart';

import '../geo/geodesy.dart';
import '../userdata/annotation.dart';

/// Interactive map tools: measuring and drawing. Pure state (no widgets), so it can be tested.
///
/// Vertices are added by tapping the map or with "Add point" at the fixed centre crosshair
/// (precise placement on a phone). A vertex is edited by tapping it (select), then moving the map
/// and pressing "Move here" — MapLibre style layers cannot be dragged, and this works one-handed.
enum ToolMode { none, measureLine, measureArea, drawPoint, drawLine, drawPolygon }

extension ToolModeX on ToolMode {
  bool get isMeasure => this == ToolMode.measureLine || this == ToolMode.measureArea;
  String get geometryType => switch (this) {
        ToolMode.drawPoint => 'Point',
        ToolMode.measureArea || ToolMode.drawPolygon => 'Polygon',
        _ => 'LineString',
      };
  int get minPoints => switch (geometryType) { 'Point' => 1, 'LineString' => 2, _ => 3 };
  String get title => switch (this) {
        ToolMode.measureLine => 'Measure distance',
        ToolMode.measureArea => 'Measure area',
        ToolMode.drawPoint => 'Draw point',
        ToolMode.drawLine => 'Draw line',
        ToolMode.drawPolygon => 'Draw polygon',
        ToolMode.none => '',
      };
}

class ToolController extends ChangeNotifier {
  ToolMode mode = ToolMode.none;
  final List<List<double>> points = [];
  int? selected;
  Annotation? editing; // existing annotation whose geometry is being edited
  final List<List<List<double>>> _history = [];

  bool get active => mode != ToolMode.none;
  bool get canFinish => points.length >= mode.minPoints;
  bool get canUndo => _history.isNotEmpty;

  void start(ToolMode m, {Annotation? edit}) {
    mode = m;
    points
      ..clear()
      ..addAll([for (final c in edit?.coordinates ?? const <List<double>>[]) [c[0], c[1]]]);
    editing = edit;
    selected = null;
    _history.clear();
    notifyListeners();
  }

  void close() {
    mode = ToolMode.none;
    points.clear();
    editing = null;
    selected = null;
    _history.clear();
    notifyListeners();
  }

  void _snapshot() => _history.add([for (final p in points) [...p]]);

  void add(List<double> lonLat) {
    if (!active) return;
    _snapshot();
    if (mode == ToolMode.drawPoint) points.clear();
    if (selected != null && mode != ToolMode.drawPoint) {
      points.insert(selected! + 1, lonLat); // insert after the selected vertex
      selected = selected! + 1;
    } else {
      points.add(lonLat);
    }
    notifyListeners();
  }

  void select(int? i) {
    selected = (i != null && i >= 0 && i < points.length && i != selected) ? i : null;
    notifyListeners();
  }

  void moveSelected(List<double> lonLat) {
    final i = selected;
    if (i == null) return;
    _snapshot();
    points[i] = lonLat;
    selected = null;
    notifyListeners();
  }

  void deleteSelected() {
    final i = selected;
    if (i == null) return;
    _snapshot();
    points.removeAt(i);
    selected = null;
    notifyListeners();
  }

  void undo() {
    if (_history.isEmpty) return;
    points
      ..clear()
      ..addAll(_history.removeLast());
    selected = null;
    notifyListeners();
  }

  void clear() {
    if (points.isEmpty) return;
    _snapshot();
    points.clear();
    selected = null;
    notifyListeners();
  }

  // ---- measurements (geodesic, WGS84) ----
  double get length => mode.geometryType == 'Polygon' ? perimeter(points) : lineLength(points);
  double get area => mode.geometryType == 'Polygon' && points.length >= 3 ? ringArea(points) : 0;
  List<double> get segments => [for (var i = 1; i < points.length; i++) distance(points[i - 1], points[i])];
  double get closingSegment => mode.geometryType == 'Polygon' && points.length >= 3 ? distance(points.last, points.first) : 0;

  String get summary {
    if (points.isEmpty) return 'Tap the map or press Add point';
    switch (mode.geometryType) {
      case 'Point':
        return '${formatCoord(points.first[1], true, false)}, ${formatCoord(points.first[0], false, false)}';
      case 'LineString':
        final seg = segments;
        return [
          'Total ${formatDistance(length)}',
          if (seg.isNotEmpty) 'last ${formatDistance(seg.last)}',
          '${points.length} pts',
        ].join(' · ');
      default:
        return points.length < 3
            ? '${points.length} of 3 points'
            : 'Area ${formatArea(area)} · perimeter ${formatDistance(length)}';
    }
  }

  // ---- map sources ----
  Map<String, Object?> toolFeatures() {
    final f = <Map<String, Object?>>[];
    if (points.length >= 2) {
      final poly = mode.geometryType == 'Polygon' && points.length >= 3;
      f.add({
        'type': 'Feature',
        'properties': {},
        'geometry': poly
            ? {
                'type': 'Polygon',
                'coordinates': [
                  [...points, points.first]
                ]
              }
            : {'type': 'LineString', 'coordinates': points},
      });
    }
    return featureCollection(f);
  }

  Map<String, Object?> vertexFeatures() {
    final f = <Map<String, Object?>>[
      for (var i = 0; i < points.length; i++)
        {
          'type': 'Feature',
          'properties': {'i': i, if (i == selected) 'sel': true},
          'geometry': {'type': 'Point', 'coordinates': points[i]},
        },
    ];
    // segment length labels at segment midpoints (measurement tools only)
    if (mode.isMeasure) {
      final pairs = [
        for (var i = 1; i < points.length; i++) (points[i - 1], points[i]),
        if (mode.geometryType == 'Polygon' && points.length >= 3) (points.last, points.first),
      ];
      for (final (a, b) in pairs) {
        f.add({
          'type': 'Feature',
          'properties': {'seg': formatDistance(distance(a, b))},
          'geometry': {'type': 'Point', 'coordinates': [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2]},
        });
      }
    }
    return featureCollection(f);
  }
}
