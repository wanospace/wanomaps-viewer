/// Map presentation of fire detections. Pure Dart: features → map features, legend, layers.
library;

import 'dataset.dart';

/// Age classes (hours since the satellite overpass). Colours stay distinct on light and dark maps;
/// every point has a white outline.
const kFireAgeClasses = [
  (maxHours: 6, label: '< 6 h', color: '#E03131'),
  (maxHours: 24, label: '6–24 h', color: '#F76707'),
  (maxHours: 48, label: '24–48 h', color: '#FAB005'),
  (maxHours: 1 << 30, label: '> 48 h', color: '#868E96'),
];

int fireAgeClass(int ms, DateTime now) {
  final h = now.difference(DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)).inMinutes / 60;
  for (var i = 0; i < kFireAgeClasses.length; i++) {
    if (h < kFireAgeClasses[i].maxHours) return i;
  }
  return kFireAgeClasses.length - 1;
}

/// Features for the map source: adds the current age class and the drawing opacity (low-confidence
/// detections are drawn fainter, never hidden).
List<Map<String, Object?>> fireMapFeatures(LayerResult r, DateTime now, double opacity) => [
      for (final f in r.features)
        {
          'type': 'Feature',
          'properties': {
            ...(f['properties'] as Map<String, Object?>),
            'age': fireAgeClass((f['properties'] as Map)['ms'] as int, now),
            'op': (f['properties'] as Map)['conf'] == 'low' ? opacity * 0.45 : opacity,
          },
          'geometry': f['geometry'],
        },
    ];

const kFireSource = 'u-fire';
const kFirePointLayer = 'u-fire-pt';

/// Heat map (density) at regional zoom, points from zoom 6.
List<Map<String, Object?>> fireLayers() => [
      {
        'id': 'u-fire-heat',
        'type': 'heatmap',
        'source': kFireSource,
        'maxzoom': 9,
        'paint': {
          'heatmap-weight': ['interpolate', ['linear'], ['coalesce', ['get', 'frp'], 1], 0, 0.3, 30, 1],
          'heatmap-intensity': ['interpolate', ['linear'], ['zoom'], 3, 0.6, 8, 1.4],
          'heatmap-radius': ['interpolate', ['linear'], ['zoom'], 3, 6, 8, 18],
          'heatmap-opacity': ['interpolate', ['linear'], ['zoom'], 6, 0.75, 9, 0],
          'heatmap-color': [
            'interpolate', ['linear'], ['heatmap-density'],
            0, 'rgba(250,176,5,0)', 0.2, 'rgba(250,176,5,0.55)', 0.5, 'rgba(247,103,7,0.75)', 1, 'rgba(201,42,42,0.9)',
          ],
        },
      },
      {
        'id': kFirePointLayer,
        'type': 'circle',
        'source': kFireSource,
        'minzoom': 6,
        'paint': {
          'circle-radius': ['interpolate', ['linear'], ['zoom'], 6, 2.5, 9, 4, 13, 7, 16, 10],
          'circle-color': [
            'match', ['get', 'age'],
            0, kFireAgeClasses[0].color, 1, kFireAgeClasses[1].color, 2, kFireAgeClasses[2].color, kFireAgeClasses[3].color,
          ],
          'circle-opacity': ['coalesce', ['get', 'op'], 0.9],
          'circle-stroke-color': '#FFFFFF',
          'circle-stroke-width': ['interpolate', ['linear'], ['zoom'], 6, 0.6, 12, 1.5],
          'circle-stroke-opacity': ['coalesce', ['get', 'op'], 0.9],
        },
      },
    ];
