/// Compose the complete MapLibre style document. Pure Dart.
///
/// Order bottom → top: basemaps (one visible) · GeoPDF maps · project layers (manifest drawing
/// order; vector display copies via file://, offline tilesets via mbtiles://) · imported GPS/GIS data.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../overlays/overlay_item.dart';
import '../wmp/style_translator.dart';
import '../wmp/wmp_color.dart';
import '../wmp/wmp_manifest.dart';
import 'basemaps.dart';

/// Bundled label fonts (see assets/glyphs): font-stack names have no spaces so file URLs stay plain.
const kLabelFont = ['OpenSansRegular'];
const kLabelFontBold = ['OpenSansBold'];

class BuiltStyle {
  final Map<String, Object?> style = {};
  final Map<String, List<String>> mapLayerIds = {}; // wmp layer uid / overlay id → MapLibre layer ids
  final List<MarkerImage> images = [];
  final List<String> notes = [];
  final List<String> queryableLayerIds = [];
  final List<String> basemapLayerIds = [];
}

String fileUrl(String path) => Uri.file(path).toString(); // file:///…

/// [manifest]/[projectDir] may be null: the map then shows the basemap and imported data only.
/// Every available basemap is in the style; only [activeBasemap] is visible, so switching is instant
/// and hidden basemaps never download tiles.
BuiltStyle buildProjectStyle({
  String? projectDir,
  WmpManifest? manifest,
  Map<String, dynamic> styles = const {},
  required List<BasemapDef> basemaps,
  required String activeBasemap,
  required String glyphs,
  List<OverlayItem> overlays = const [],
  Set<String> hiddenOverlays = const {},
  Map<String, bool> visibilityOverrides = const {},
}) {
  final out = BuiltStyle();
  final sources = <String, Object?>{};
  final layers = <Map<String, Object?>>[
    {'id': 'background', 'type': 'background', 'paint': {'background-color': '#EEF1EF'}},
  ];
  for (final b in basemaps) {
    if (b.tiles == null) continue;
    sources['src-${b.layerId}'] = {
      'type': 'raster',
      'tiles': [b.tiles],
      'tileSize': 256,
      'maxzoom': b.maxZoom,
      if (b.attribution.isNotEmpty) 'attribution': b.attribution,
    };
    layers.add({
      'id': b.layerId,
      'type': 'raster',
      'source': 'src-${b.layerId}',
      'layout': {'visibility': b.id == activeBasemap ? 'visible' : 'none'},
    });
    out.basemapLayerIds.add(b.layerId);
  }

  // georeferenced PDF maps: above the basemap, below project data
  for (final o in overlays.where((o) => o.kind == OverlayKind.geopdf)) {
    final corners = o.corners;
    if (corners == null || !File(o.imagePath).existsSync()) continue;
    sources['ovl-${o.id}'] = {'type': 'image', 'url': fileUrl(o.imagePath), 'coordinates': corners};
    final id = 'ovl-${o.id}-image';
    layers.add({
      'id': id,
      'type': 'raster',
      'source': 'ovl-${o.id}',
      'paint': {'raster-fade-duration': 0},
      'layout': {'visibility': hiddenOverlays.contains(o.id) ? 'none' : 'visible'},
    });
    out.mapLayerIds[o.id] = [id];
  }

  if (manifest != null && projectDir != null) {
    _addProject(out, sources, layers, projectDir, manifest, styles, visibilityOverrides);
  }

  // GPS / GIS files on top
  for (final o in overlays.where((o) => o.kind == OverlayKind.vector)) {
    if (!File(o.geojsonPath).existsSync()) continue;
    final src = 'ovl-${o.id}';
    sources[src] = {'type': 'geojson', 'data': fileUrl(o.geojsonPath)};
    final vis = hiddenOverlays.contains(o.id) ? 'none' : 'visible';
    final color = wmpColorToRgba(o.color) ?? '#E53935';
    final ids = <String>[];
    void add(Map<String, Object?> l, {bool queryable = true}) {
      final layout = Map<String, Object?>.from((l['layout'] as Map?) ?? const {})..['visibility'] = vis;
      layers.add({...l, 'source': src, 'layout': layout});
      ids.add(l['id'] as String);
      if (queryable) out.queryableLayerIds.add(l['id'] as String);
    }

    add({
      'id': '$src-fill',
      'type': 'fill',
      'filter': ['==', ['geometry-type'], 'Polygon'],
      'paint': {'fill-color': color, 'fill-opacity': 0.2},
    });
    add({
      'id': '$src-line',
      'type': 'line',
      'filter': ['!=', ['geometry-type'], 'Point'],
      'layout': {'line-join': 'round', 'line-cap': 'round'},
      'paint': {'line-color': color, 'line-width': 2.5},
    });
    add({
      'id': '$src-point',
      'type': 'circle',
      'filter': ['==', ['geometry-type'], 'Point'],
      'paint': {'circle-color': color, 'circle-radius': 6, 'circle-stroke-color': '#FFFFFF', 'circle-stroke-width': 2},
    });
    add({
      'id': '$src-label',
      'type': 'symbol',
      'minzoom': 11,
      'layout': {
        'text-field': ['coalesce', ['get', 'name'], ''],
        'text-font': kLabelFont,
        'text-size': 12,
        'text-offset': [0, 1.1],
        'text-anchor': 'top',
        'text-optional': true,
      },
      'paint': {'text-color': '#1F2937', 'text-halo-color': '#FFFFFF', 'text-halo-width': 1.5},
    }, queryable: false);
    out.mapLayerIds[o.id] = ids;
  }

  out.style.addAll({
    'version': 8,
    'name': manifest?.projectName ?? 'WanoMaps',
    'glyphs': glyphs,
    'sources': sources,
    'layers': layers,
  });
  return out;
}

void _addProject(BuiltStyle out, Map<String, Object?> sources, List<Map<String, Object?>> layers, String projectDir,
    WmpManifest manifest, Map<String, dynamic> styles, Map<String, bool> visibilityOverrides) {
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
      layers.add({
        'id': id,
        'type': 'raster',
        'source': srcId,
        'paint': {'raster-fade-duration': 0},
        'layout': {'visibility': visible ? 'visible' : 'none'},
      });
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
        if (l['type'] == 'symbol' && layout.containsKey('text-field')) {
          final bold = (layout['text-font'] as List?)?.any((f) => '$f'.contains('Bold')) ?? false;
          layout['text-font'] = bold ? kLabelFontBold : kLabelFont;
        }
        layers.add({...l, 'layout': layout});
        ids.add(l['id'] as String);
        if (l['type'] != 'symbol' || layout.containsKey('icon-image')) out.queryableLayerIds.add(l['id'] as String);
      }
    }
    out.mapLayerIds[layer.uid] = ids;
  }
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
