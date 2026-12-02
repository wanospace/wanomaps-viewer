/// Compose a complete MapLibre style document for an imported project. Pure Dart.
///
/// Sources: basemap (optional, online), one GeoJSON source per vector layer (display copy on
/// disk, loaded natively by MapLibre via file://), one raster source per offline tileset
/// (mbtiles:// read natively by MapLibre Native). Layers follow the manifest drawing order.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../wmp/style_translator.dart';
import '../wmp/wmp_manifest.dart';

enum Basemap { osm, none }

const kGlyphs = 'https://demotiles.maplibre.org/font/{fontstack}/{range}.pbf';
const kLabelFont = ['Open Sans Regular'];

class BuiltStyle {
  final Map<String, Object?> style = {};
  final Map<String, List<String>> mapLayerIds = {}; // wmp layer uid → MapLibre layer ids
  final List<MarkerImage> images = [];
  final List<String> notes = [];
  final List<String> queryableLayerIds = [];
}

String fileUrl(String path) => Uri.file(path).toString(); // file:///…

BuiltStyle buildProjectStyle({
  required String projectDir,
  required WmpManifest manifest,
  required Map<String, dynamic> styles,
  required Basemap basemap,
  Map<String, bool> visibilityOverrides = const {},
}) {
  final out = BuiltStyle();
  final sources = <String, Object?>{};
  final layers = <Map<String, Object?>>[
    {'id': 'background', 'type': 'background', 'paint': {'background-color': '#EEF1EF'}},
  ];
  if (basemap == Basemap.osm) {
    sources['basemap-osm'] = {
      'type': 'raster',
      'tiles': ['https://tile.openstreetmap.org/{z}/{x}/{y}.png'],
      'tileSize': 256,
      'maxzoom': 19,
      'attribution': '© OpenStreetMap contributors',
    };
    layers.add({'id': 'basemap-osm', 'type': 'raster', 'source': 'basemap-osm'});
  }

  final effective = effectiveVisibility(manifest);
  for (final layer in manifest.layers) {
    // drawing order bottom → top
    final visible = visibilityOverrides[layer.uid] ?? effective[layer.uid] ?? layer.visible;
    final ids = <String>[];
    if (layer.isRasterTiles) {
      final ts = manifest.tileset(layer.tilesetUid ?? '');
      if (ts == null) continue;
      final path = p.joinAll([projectDir, ...ts.assetPath.split('/')]);
      final srcId = 'wmp-ts-${ts.uid}';
      sources[srcId] = {
        'type': 'raster',
        'url': 'mbtiles://${Uri.file(path).path}',
        'tileSize': 256,
        'minzoom': ts.minZoom,
        'maxzoom': ts.maxZoom,
        if (ts.attribution.isNotEmpty) 'attribution': ts.attribution,
      };
      final id = 'wmp-${layer.uid}-raster';
      layers.add({'id': id, 'type': 'raster', 'source': srcId, 'layout': {'visibility': visible ? 'visible' : 'none'}});
      ids.add(id);
    } else if (layer.isVector) {
      final file = p.join(projectDir, 'display', '${layer.uid}.geojson');
      if (!File(file).existsSync()) {
        out.notes.add("Layer '${layer.name}' has no display data and is not drawn.");
        continue;
      }
      final srcId = 'wmp-src-${layer.uid}';
      sources[srcId] = {'type': 'geojson', 'data': fileUrl(file), 'promoteId': 'wmp_fid'};
      final t = translateLayerStyle(layer: layer, styles: styles, sourceId: srcId);
      out.notes.addAll(t.notes);
      out.images.addAll(t.images);
      for (final l in t.layers) {
        final layout = Map<String, Object?>.from((l['layout'] as Map?) ?? const {});
        layout['visibility'] = visible ? 'visible' : 'none';
        if (l['type'] == 'symbol' && layout.containsKey('text-field')) layout['text-font'] = kLabelFont;
        layers.add({...l, 'layout': layout});
        ids.add(l['id'] as String);
        if (l['type'] != 'symbol' || layout.containsKey('icon-image')) out.queryableLayerIds.add(l['id'] as String);
      }
    }
    out.mapLayerIds[layer.uid] = ids;
  }
  out.style.addAll({
    'version': 8,
    'name': manifest.projectName,
    'glyphs': kGlyphs,
    'sources': sources,
    'layers': layers,
  });
  return out;
}

/// Effective visibility: a layer is visible only if it and all ancestor groups are visible (spec §7).
Map<String, bool> effectiveVisibility(WmpManifest m) {
  final out = <String, bool>{};
  void walk(List<WmpTreeNode> nodes, bool parentVisible) {
    for (final n in nodes) {
      switch (n) {
        case WmpTreeGroup g:
          walk(g.children, parentVisible && g.visible);
        case WmpTreeLayer l:
          out[l.layerUid] = parentVisible && (m.layer(l.layerUid)?.visible ?? true);
      }
    }
  }

  walk(m.layerTree, true);
  return out;
}
