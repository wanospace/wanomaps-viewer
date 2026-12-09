/// The style the printed map is drawn with. Pure Dart.
///
/// MapLibre's snapshotter renders the style document only, without anything added at runtime
/// (GeoJSON data, raster overlays, marker icons). This writes the current state into a copy of
/// the style: user data inline, raster overlays as sources, and plain dots for markers whose
/// icons exist only at runtime. Editing helpers (selection, drawing tool, GPS) are left out.
library;

import 'dart:convert';

/// A raster layer's tile template, or several joined by newlines when the server needs the layer
/// drawn in parts (each part is its own map source, drawn in order).
List<String> splitTileTemplates(String tiles) => tiles.split('\n');

class PrintRaster {
  const PrintRaster.tiles(this.id, String this.tiles,
      {this.maxZoom = 22, this.opacity = 1, this.tileSize = 256, this.belowMaps = false})
      : imageUrl = null,
        corners = null;
  const PrintRaster.image(this.id, String this.imageUrl, List<List<double>> this.corners,
      {this.opacity = 1, this.belowMaps = false})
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
  final bool belowMaps; // drawn below the project layers and imported files (above PDF maps)
}

const _dropPrefixes = ['u-sel', 'u-tool', 'u-gps', 'u-route', 'u-live'];

Map<String, Object?> printStyle(
  Map<String, Object?> base, {
  Map<String, Map<String, Object?>> data = const {},
  List<PrintRaster> rasters = const [], // bottom → top
  bool annotationsVisible = true,
  bool labelsVisible = true, // labels of my drawings and tracks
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
    if (!labelsVisible && (id == 'u-ann-label' || id == 'u-tracks-label')) return true;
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
  // rasters below the user's maps go just above the anchor (if the style has one)
  var belowAt = layers.indexWhere((l) => l['id'] == 'anchor-below-maps') + 1;
  for (final r in rasters) {
    // a tile layer can come in parts (one template per line), each its own source
    final parts = r.tiles != null ? splitTileTemplates(r.tiles!) : const <String>[''];
    for (var i = 0; i < parts.length; i++) {
      final src = i == 0 ? 'print-${r.id}' : 'print-${r.id}~$i';
      sources[src] = r.tiles != null
          ? {'type': 'raster', 'tiles': [parts[i]], 'tileSize': r.tileSize, 'maxzoom': r.maxZoom}
          : {'type': 'image', 'url': r.imageUrl, 'coordinates': r.corners};
      final below = r.belowMaps && belowAt > 0;
      final pos = below ? belowAt++ : at;
      at++; // either this layer goes here, or one was inserted below this point
      layers.insert(pos, {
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
  }
  style['layers'] = layers;
  return style;
}

String? _webUrl(Object? s) {
  if (s is! Map) return null;
  final urls = [...?(s['tiles'] as List?)?.map((e) => '$e'), if (s['url'] != null) '${s['url']}'];
  return urls.where((u) => u.startsWith('http://') || u.startsWith('https://')).firstOrNull;
}

/// Hosts the style loads map pictures from over the internet.
Set<String> onlineHosts(Map<String, Object?> style) => {
      for (final s in (style['sources'] as Map).values)
        if (_webUrl(s) case final u?) Uri.parse(u.replaceAll(RegExp(r'[{}]'), '')).host,
    };

/// The style without internet sources and their layers, so a print without a connection does not wait for
/// tiles that never come. Project data, opened PDF maps, offline basemaps and pictures already made stay.
Map<String, Object?> withoutOnlineSources(Map<String, Object?> style) {
  final sources = (style['sources'] as Map).cast<String, Object?>();
  final gone = {for (final e in sources.entries) if (_webUrl(e.value) != null) e.key};
  return {
    ...style,
    'sources': {for (final e in sources.entries) if (!gone.contains(e.key)) e.key: e.value},
    'layers': [for (final l in style['layers'] as List) if (!gone.contains((l as Map)['source'])) l],
  };
}
