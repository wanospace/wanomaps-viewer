/// The style the printed map is drawn with. Pure Dart.
///
/// MapLibre's snapshotter renders the style document only, without anything added at runtime
/// (GeoJSON data, raster overlays, marker icons). This writes the current state into a copy of
/// the style: user data inline, raster overlays as sources, and plain dots for markers whose
/// icons exist only at runtime. Editing helpers (selection, drawing tool, GPS) are left out.
library;

import 'dart:convert';

class PrintRaster {
  const PrintRaster.tiles(this.id, String this.tiles, {this.maxZoom = 22, this.opacity = 1, this.tileSize = 256})
      : imageUrl = null,
        corners = null;
  const PrintRaster.image(this.id, String this.imageUrl, List<List<double>> this.corners, {this.opacity = 1})
      : tiles = null,
        maxZoom = 22,
        tileSize = 256;
  final String id;
  final String? tiles; // XYZ / bbox template
  final int maxZoom;
  final String? imageUrl; // file:// picture
  final List<List<double>>? corners; // [lon, lat] top-left, top-right, bottom-right, bottom-left
  final double opacity;
  final int tileSize;
}

const _dropPrefixes = ['u-sel', 'u-tool', 'u-gps', 'u-route', 'u-live'];

Map<String, Object?> printStyle(
  Map<String, Object?> base, {
  Map<String, Map<String, Object?>> data = const {},
  List<PrintRaster> rasters = const [], // bottom → top
  bool annotationsVisible = true,
  Map<String, ({String color, double radius})> markerDots = const {}, // runtime icon id → dot to draw instead
}) {
  final style = (jsonDecode(jsonEncode(base)) as Map).cast<String, Object?>();
  final sources = (style['sources'] as Map).cast<String, Object?>();
  for (final MapEntry(:key, :value) in data.entries) {
    final s = sources[key];
    if (s is Map) s['data'] = value;
  }
  final layers = [for (final l in style['layers'] as List) (l as Map).cast<String, Object?>()];
  layers.removeWhere((l) {
    final id = l['id'] as String;
    if (_dropPrefixes.any(id.startsWith)) return true;
    if (id.startsWith('u-ann') && !annotationsVisible) return true;
    return false;
  });
  final pointAt = layers.indexWhere((l) => l['id'] == 'u-ann-point');
  if (pointAt >= 0) {
    layers[pointAt] = {
      'id': 'u-ann-dot',
      'type': 'circle',
      'source': 'u-ann',
      'filter': ['==', ['geometry-type'], 'Point'],
      'paint': {'circle-radius': 6, 'circle-color': ['get', 'color'], 'circle-stroke-color': '#FFFFFF', 'circle-stroke-width': 2},
    };
  }
  // project point symbols drawn with runtime icons: a dot in the symbol's colour instead
  for (var i = 0; i < layers.length; i++) {
    final l = layers[i];
    final icon = (l['layout'] as Map?)?['icon-image'];
    final dot = icon is String ? markerDots[icon] : null;
    if (l['type'] != 'symbol' || dot == null) continue;
    layers[i] = {
      for (final k in ['source', 'source-layer', 'filter', 'minzoom', 'maxzoom'])
        if (l.containsKey(k)) k: l[k],
      'id': '${l['id']}-dot',
      'type': 'circle',
      if ((l['layout'] as Map)['visibility'] != null) 'layout': {'visibility': (l['layout'] as Map)['visibility']},
      'paint': {'circle-radius': dot.radius, 'circle-color': dot.color, 'circle-stroke-color': '#FFFFFF', 'circle-stroke-width': 1},
    };
  }
  var at = layers.indexWhere((l) => l['id'] == 'u-fire-heat');
  if (at < 0) at = layers.length;
  for (final r in rasters) {
    final src = 'print-${r.id}';
    sources[src] = r.tiles != null
        ? {'type': 'raster', 'tiles': [r.tiles], 'tileSize': r.tileSize, 'maxzoom': r.maxZoom}
        : {'type': 'image', 'url': r.imageUrl, 'coordinates': r.corners};
    layers.insert(at++, {
      'id': src,
      'type': 'raster',
      'source': src,
      'paint': {
        'raster-opacity': r.opacity,
        'raster-fade-duration': 0,
        if (r.imageUrl != null) 'raster-resampling': 'nearest',
      },
    });
  }
  style['layers'] = layers;
  return style;
}
