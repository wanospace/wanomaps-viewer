/// Compose the complete MapLibre style document. Pure Dart.
///
/// Order bottom → top: basemaps (one visible) · GeoPDF maps · project layers (manifest drawing
/// order; vector display copies via file://, offline tilesets via mbtiles://) · imported GPS/GIS data.
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import '../overlays/overlay_item.dart';
import '../wmp/style_translator.dart';
import '../wmp/wmp_color.dart';
import '../wmp/wmp_manifest.dart';
import '../intel/fire_style.dart';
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
  final List<String> userQueryableLayerIds = [];
  final Map<String, (String, Map<String, num>)> fadeBase = {}; // layer id → type, opacity paint values at 100 %
}

/// OpenStreetMap reference layers (OpenFreeMap vector tiles, OpenMapTiles schema): id, name, tile layer,
/// classes. Lines only, no labels, so no extra glyphs. Each is switched on and placed above or below the
/// project by the user (settings refLayers / refBelow); none is on by default.
/// shortcut: online only, no offline cache; upgrade to an offline MBTiles extract if field teams need it.
const kRefLayers = [
  ('roads-major', 'Main roads', 'transportation', ['motorway', 'trunk', 'primary', 'secondary']),
  ('roads-minor', 'Small roads & tracks', 'transportation', ['tertiary', 'minor', 'service', 'track', 'path']),
  ('rivers-major', 'Big rivers', 'waterway', ['river', 'canal']),
  ('rivers-minor', 'Small rivers & streams', 'waterway', ['stream', 'drain', 'ditch']),
];
const kRefSource = 'osm-ref';
const kRefAttribution = 'Roads & rivers: OpenFreeMap © OpenMapTiles, data © OpenStreetMap';
String refKey(String id) => 'ref-$id'; // key in [BuiltStyle.mapLayerIds]

List<Map<String, Object?>> _refLayers(BuiltStyle out, String id, {required bool on}) {
  final (_, _, tileLayer, classes) = kRefLayers.firstWhere((r) => r.$1 == id);
  final road = tileLayer == 'transportation', major = id.endsWith('major');
  // zoom must stay the top-level interpolate, so the casing gets its own scaled stops
  List<Object> width([double k = 1]) => ['interpolate', ['linear'], ['zoom'], 6, (major ? 0.8 : 0.3) * k, 12, (major ? 2.2 : 1) * k, 16, (major ? 6 : 3) * k];
  final layout = {'visibility': on ? 'visible' : 'none', 'line-cap': 'round', 'line-join': 'round'};
  final base = {
    'type': 'line', 'source': kRefSource, 'source-layer': tileLayer, 'minzoom': major ? 5 : 10,
    'filter': ['all', ['==', ['geometry-type'], 'LineString'], ['in', ['get', 'class'], ['literal', classes]]],
  };
  final layers = [
    if (road) {...base, 'id': 'ref-$id-casing', 'layout': layout, 'paint': {'line-color': '#FFFFFF', 'line-width': width(1.8), 'line-opacity': 0.9}},
    {...base, 'id': 'ref-$id', 'layout': layout, 'paint': {
      'line-color': road ? (major ? '#E8A33D' : ['case', ['==', ['get', 'class'], 'track'], '#9C7A54', '#7D838C']) : '#3B82C4',
      'line-width': width(),
      if (!road && !major) 'line-opacity': 0.85,
    }},
  ];
  out.mapLayerIds[refKey(id)] = [for (final l in layers) l['id'] as String];
  return layers;
}

/// Labels of my drawings and tracks, switched together from the layer panel (and left out of prints when off).
const kUserLabelLayers = ['u-ann-label', 'u-tracks-label'];

/// Style layer marking where data layers drawn "below my maps" go (see [buildProjectStyle]).
const kBelowMapsAnchor = 'anchor-below-maps';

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
  double labelScale = 1.25,
  Map<String, double> opacity = const {}, // wmp layer uid / overlay id → 0..1, set in the layer panel
  bool reference = false, // OpenStreetMap roads and rivers available (online services on)
  List<String> refOn = const [], // reference layers switched on
  List<String> refBelow = const [], // reference layers drawn below the project (the rest above it)
}) {
  final out = BuiltStyle();
  final sources = <String, Object?>{};
  final layers = <Map<String, Object?>>[
    {'id': 'background', 'type': 'background', 'paint': {'background-color': '#EEF1EF'}},
  ];
  for (final b in basemaps) {
    if (!b.hasSource) continue;
    final src = 'src-${b.layerId}';
    final vis = {'visibility': b.id == activeBasemap ? 'visible' : 'none'};
    if (b.kind == BasemapKind.hillshade) {
      sources[src] = {
        'type': 'raster-dem',
        'tiles': [b.tiles],
        'tileSize': 256,
        'encoding': 'terrarium',
        'maxzoom': b.maxZoom,
        if (b.attribution.isNotEmpty) 'attribution': b.attribution,
      };
      layers.add({
        'id': b.layerId,
        'type': 'hillshade',
        'source': src,
        'layout': vis,
        'paint': {'hillshade-exaggeration': 0.6, 'hillshade-shadow-color': '#3D4A44', 'hillshade-highlight-color': '#FFFFFF'},
      });
    } else {
      sources[src] = {
        'type': 'raster',
        if (b.tiles != null) 'tiles': [b.tiles] else 'url': b.url,
        'tileSize': 256,
        'minzoom': b.minZoom,
        'maxzoom': b.maxZoom,
        if (b.attribution.isNotEmpty) 'attribution': b.attribution,
      };
      layers.add({'id': b.layerId, 'type': 'raster', 'source': src, 'layout': vis, 'paint': {'raster-fade-duration': 150}});
    }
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

  // Data layers the user puts below their own maps are inserted here: above the PDF maps, below
  // project layers and imported files. An invisible layer, only a position in the stack.
  layers.add({'id': kBelowMapsAnchor, 'type': 'background', 'layout': {'visibility': 'none'}, 'paint': {'background-opacity': 0}});
  if (reference) {
    sources[kRefSource] = {'type': 'vector', 'url': 'https://tiles.openfreemap.org/planet', 'attribution': kRefAttribution};
    for (final (id, _, _, _) in kRefLayers) {
      if (refBelow.contains(id)) layers.addAll(_refLayers(out, id, on: refOn.contains(id)));
    }
  }

  if (manifest != null && projectDir != null) {
    _addProject(out, sources, layers, projectDir, manifest, styles, visibilityOverrides, labelScale);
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

  if (reference) {
    for (final (id, _, _, _) in kRefLayers) {
      if (!refBelow.contains(id)) layers.addAll(_refLayers(out, id, on: refOn.contains(id)));
    }
  }
  _applyOpacity(out, layers, opacity);
  addUserLayers(out, sources, layers);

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
    WmpManifest manifest, Map<String, dynamic> styles, Map<String, bool> visibilityOverrides, double labelScale) {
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
          layout['text-size'] = readableLabelSize((layout['text-size'] as num?)?.toDouble(), labelScale);
        }
        layers.add({...l, 'layout': layout});
        ids.add(l['id'] as String);
        if (l['type'] != 'symbol' || layout.containsKey('icon-image')) out.queryableLayerIds.add(l['id'] as String);
      }
    }
    out.mapLayerIds[layer.uid] = ids;
  }
}

/// Paint properties that fade a layer, by layer type.
const _fadeProps = {
  'fill': ['fill-opacity'],
  'line': ['line-opacity'],
  'circle': ['circle-opacity', 'circle-stroke-opacity'],
  'symbol': ['icon-opacity', 'text-opacity'],
  'raster': ['raster-opacity'],
  'fill-extrusion': ['fill-extrusion-opacity'],
  'heatmap': ['heatmap-opacity'],
};

/// Records each map layer's opacity values at 100 % in [BuiltStyle.fadeBase] and multiplies them by
/// the user's opacity for that WMP layer or imported file.
/// shortcut: an opacity given as an expression is left as it is; none of ours or Builder's are expressions today.
void _applyOpacity(BuiltStyle out, List<Map<String, Object?>> layers, Map<String, double> opacity) {
  final byId = {for (final l in layers) l['id']: l};
  out.mapLayerIds.forEach((key, ids) {
    for (final id in ids) {
      final l = byId[id];
      final type = l?['type'] as String?;
      final props = _fadeProps[type];
      if (l == null || props == null) continue;
      final paint = Map<String, Object?>.from((l['paint'] as Map?) ?? const {});
      final base = <String, num>{
        for (final p in props)
          if (paint[p] == null || paint[p] is num) p: (paint[p] as num?) ?? 1,
      };
      out.fadeBase[id] = (type!, base);
      final k = opacity[key];
      if (k == null || k >= 1) continue;
      base.forEach((p, v) => paint[p] = v * k);
      l['paint'] = paint;
    }
  });
}

/// Opacity paint values for every map layer of [key] at [k], from [BuiltStyle.fadeBase]: layer id →
/// (type, values), for changing a running map.
Map<String, (String, Map<String, num>)> fadedPaint(BuiltStyle b, String key, double k) => {
      for (final id in b.mapLayerIds[key] ?? const <String>[])
        if (b.fadeBase[id] case (final type, final base)) id: (type, {for (final e in base.entries) e.key: e.value * k}),
    };

/// Smallest label size drawn on the phone (px) before the user's scale is applied.
const kMinLabelPx = 10.0;

/// QGIS label sizes are made for print (a 5.5 pt label becomes 7 px): raise them to a readable
/// minimum, then apply the user's label size setting.
double readableLabelSize(double? px, double scale) =>
    double.parse((math.max(px ?? 12, kMinLabelPx) * scale).toStringAsFixed(2));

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

/// Runtime GeoJSON sources for user content, replaced with `setGeoJsonSource` while the map runs.
abstract final class UserSource {
  static const tracks = 'u-tracks', live = 'u-live', annotations = 'u-ann', selection = 'u-sel';
  static const tool = 'u-tool', toolVertices = 'u-toolv', gps = 'u-gps', route = 'u-route';
}

const kGpsArrowImage = 'gps-arrow';

void addUserLayers(BuiltStyle out, Map<String, Object?> sources, List<Map<String, Object?>> layers) {
  const empty = {'type': 'FeatureCollection', 'features': <Object>[]};
  for (final s in [UserSource.route, UserSource.tracks, UserSource.live, UserSource.selection, UserSource.annotations,
    UserSource.tool, UserSource.toolVertices, UserSource.gps]) {
    sources[s] = {'type': 'geojson', 'data': empty};
  }
  // intelligence overlays sit above project data and below the user's own drawings and GPS
  sources[kFireSource] = {'type': 'geojson', 'data': empty};
  layers.addAll(fireLayers());
  const poly = ['==', ['geometry-type'], 'Polygon'], notPoint = ['!=', ['geometry-type'], 'Point'], point = ['==', ['geometry-type'], 'Point'];
  const round = {'line-join': 'round', 'line-cap': 'round'};
  layers.addAll([
    {'id': 'u-route-casing', 'type': 'line', 'source': UserSource.route, 'layout': round, 'paint': {'line-color': '#FFFFFF', 'line-width': 9}},
    {'id': 'u-route-line', 'type': 'line', 'source': UserSource.route, 'layout': round,
      'paint': {'line-color': ['case', ['==', ['get', 'alt'], true], '#90A4AE', '#1565C0'], 'line-width': 5}},
    {'id': 'u-tracks-line', 'type': 'line', 'source': UserSource.tracks, 'layout': round,
      'paint': {'line-color': ['coalesce', ['get', 'color'], '#D81B60'], 'line-width': 4, 'line-opacity': 0.85}},
    {'id': 'u-tracks-label', 'type': 'symbol', 'source': UserSource.tracks,
      'layout': {'text-field': ['get', 'name'], 'text-font': kLabelFont, 'text-size': 12, 'symbol-placement': 'line',
        'text-optional': true, 'symbol-spacing': 400},
      'paint': {'text-color': '#880E4F', 'text-halo-color': '#FFFFFF', 'text-halo-width': 1.5}},
    {'id': 'u-live-line', 'type': 'line', 'source': UserSource.live, 'layout': round, 'paint': {'line-color': '#D81B60', 'line-width': 5}},
    {'id': 'u-sel-fill', 'type': 'fill', 'source': UserSource.selection, 'filter': poly, 'paint': {'fill-color': '#FFD600', 'fill-opacity': 0.25}},
    {'id': 'u-sel-line', 'type': 'line', 'source': UserSource.selection, 'filter': notPoint, 'layout': round,
      'paint': {'line-color': '#FFD600', 'line-width': 4}},
    {'id': 'u-sel-point', 'type': 'circle', 'source': UserSource.selection, 'filter': point,
      'paint': {'circle-radius': 12, 'circle-color': 'rgba(255,214,0,0.3)', 'circle-stroke-color': '#FFD600', 'circle-stroke-width': 3}},
    {'id': 'u-ann-fill', 'type': 'fill', 'source': UserSource.annotations, 'filter': poly,
      'paint': {'fill-color': ['get', 'color'], 'fill-opacity': ['get', 'opacity']}},
    {'id': 'u-ann-line', 'type': 'line', 'source': UserSource.annotations, 'filter': notPoint, 'layout': round,
      'paint': {'line-color': ['get', 'color'], 'line-width': ['get', 'width']}},
    {'id': 'u-ann-point', 'type': 'symbol', 'source': UserSource.annotations, 'filter': point,
      'layout': {'icon-image': ['get', 'icon'], 'icon-anchor': ['get', 'anchor'], 'icon-allow-overlap': true, 'icon-ignore-placement': true}},
    // polygons get their label in the middle, points under the marker; no minzoom so it prints at any scale
    {'id': 'u-ann-label', 'type': 'symbol', 'source': UserSource.annotations,
      'layout': {
        'text-field': ['get', 'name'], 'text-font': kLabelFont, 'text-size': 12,
        'text-anchor': ['case', poly, 'center', 'top'], 'text-offset': ['case', poly, ['literal', [0, 0]], ['literal', [0, 0.6]]],
        'text-optional': true, 'symbol-placement': 'point',
      },
      'paint': {'text-color': '#111827', 'text-halo-color': '#FFFFFF', 'text-halo-width': 1.5}},
    {'id': 'u-tool-fill', 'type': 'fill', 'source': UserSource.tool, 'filter': poly, 'paint': {'fill-color': '#2962FF', 'fill-opacity': 0.18}},
    {'id': 'u-tool-line', 'type': 'line', 'source': UserSource.tool, 'filter': notPoint, 'layout': round,
      'paint': {'line-color': '#2962FF', 'line-width': 3, 'line-dasharray': [2, 1]}},
    {'id': 'u-tool-seglabel', 'type': 'symbol', 'source': UserSource.toolVertices, 'filter': ['has', 'seg'],
      'layout': {'text-field': ['get', 'seg'], 'text-font': kLabelFontBold, 'text-size': 11, 'text-offset': [0, -1.2], 'text-allow-overlap': true},
      'paint': {'text-color': '#0D47A1', 'text-halo-color': '#FFFFFF', 'text-halo-width': 1.5}},
    {'id': 'u-toolv', 'type': 'circle', 'source': UserSource.toolVertices, 'filter': ['!', ['has', 'seg']],
      'paint': {
        'circle-radius': ['case', ['==', ['get', 'sel'], true], 10, 7],
        'circle-color': ['case', ['==', ['get', 'sel'], true], '#FF6D00', '#FFFFFF'],
        'circle-stroke-color': '#2962FF', 'circle-stroke-width': 3,
      }},
    {'id': 'u-gps-tail', 'type': 'line', 'source': UserSource.gps, 'filter': ['==', ['geometry-type'], 'LineString'], 'layout': round,
      'paint': {'line-color': '#D81B60', 'line-width': 5}},
    {'id': 'u-gps-acc', 'type': 'fill', 'source': UserSource.gps, 'filter': poly, 'paint': {'fill-color': '#1E88E5', 'fill-opacity': 0.12}},
    {'id': 'u-gps-acc-line', 'type': 'line', 'source': UserSource.gps, 'filter': poly, 'paint': {'line-color': '#1E88E5', 'line-width': 1, 'line-opacity': 0.5}},
    {'id': 'u-gps-heading', 'type': 'symbol', 'source': UserSource.gps, 'filter': ['all', point, ['has', 'heading']],
      'layout': {'icon-image': kGpsArrowImage, 'icon-rotate': ['get', 'heading'], 'icon-rotation-alignment': 'map',
        'icon-allow-overlap': true, 'icon-ignore-placement': true}},
    {'id': 'u-gps-dot', 'type': 'circle', 'source': UserSource.gps, 'filter': point,
      'paint': {'circle-radius': 7, 'circle-color': '#1E88E5', 'circle-stroke-color': '#FFFFFF', 'circle-stroke-width': 3}},
  ]);
  out.userQueryableLayerIds.addAll(['u-ann-point', 'u-ann-line', 'u-ann-fill', 'u-tracks-line', kFirePointLayer]);
}
