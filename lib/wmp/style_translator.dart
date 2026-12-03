/// WMP portable styles (styles.json, spec §12) → MapLibre style-spec layers. Pure Dart.
///
/// Every renderer is flattened into (filter, symbol) "classes"; each class becomes one or two
/// MapLibre layers (fill + outline, line, circle, or symbol). This reproduces QGIS semantics:
/// categorized/graduated draw only matching features (plus the default class), rule-based draws
/// every matching rule. Anything not translatable is reported in [StyleTranslation.notes].
library;

import 'wmp_color.dart';
import 'wmp_manifest.dart';

class StyleClass {
  const StyleClass(this.filter, this.symbolId, this.label);
  final List<Object?>? filter; // MapLibre expression or null (= all features)
  final String symbolId;
  final String label;
}

/// A marker image the app must register with the map before adding the layers.
class MarkerImage {
  const MarkerImage({required this.id, this.shape, this.iconAsset, required this.sizePx, this.fill, this.stroke,
      this.strokeWidth = 0});
  final String id;
  final String? shape; // square, triangle, diamond, star, cross, x (circle uses a circle layer)
  final String? iconAsset; // path inside the .wmp (styles/icons/<sha>.png)
  final double sizePx;
  final String? fill, stroke;
  final double strokeWidth;
}

class StyleTranslation {
  final List<Map<String, Object?>> layers = [];
  final List<MarkerImage> images = [];
  final List<String> notes = [];
  final List<StyleClass> classes = [];
}

/// Translate one WMP vector layer.
///
/// [sourceId]: MapLibre source holding the layer's features (GeoJSON or vector tiles).
/// [sourceLayer]: set for vector-tile sources.
StyleTranslation translateLayerStyle({
  required WmpLayer layer,
  required Map<String, dynamic> styles,
  required String sourceId,
  String? sourceLayer,
}) {
  final out = StyleTranslation();
  final symbols = (styles['symbols'] as Map?)?.cast<String, dynamic>() ?? const {};
  final styleDefs = (styles['styles'] as Map?)?.cast<String, dynamic>() ?? const {};
  final labels = (styles['labels'] as Map?)?.cast<String, dynamic>() ?? const {};
  final style = styleDefs[layer.styleId] as Map?;
  if (style == null) {
    out.notes.add("Layer '${layer.name}': no portable style — a default symbol is used.");
    out.classes.add(const StyleClass(null, '', 'default'));
  } else {
    out.classes.addAll(_classes(style, layer, out.notes));
  }
  final opacity = (style?['opacity'] as num?)?.toDouble() ?? 1.0;
  for (final (i, cls) in out.classes.indexed) {
    final sym = (symbols[cls.symbolId] as Map?)?.cast<String, dynamic>() ?? _defaultSymbol(layer.geometryType);
    final base = <String, Object?>{
      'source': sourceId,
      if (sourceLayer != null) 'source-layer': sourceLayer,
      if (cls.filter != null) 'filter': cls.filter,
      if (layer.minZoom != null) 'minzoom': layer.minZoom,
      if (layer.maxZoom != null) 'maxzoom': layer.maxZoom,
      'metadata': {'wmp:layer': layer.uid, 'wmp:class': cls.label},
    };
    final id = 'wmp-${layer.uid}-$i';
    _symbolLayers(id, base, sym, opacity, layer, out);
  }
  final label = labels[layer.labelId] as Map?;
  if (label != null) {
    final rules = (label['rules'] as List?)?.whereType<Map>().toList();
    if (rules == null || rules.isEmpty) {
      out.layers.add(_labelLayer('wmp-${layer.uid}-label', sourceId, sourceLayer, label.cast<String, dynamic>(), layer));
    } else {
      // Rule-based labels: one symbol layer per rule, each with its own filter (all matching rules draw).
      for (final (i, r) in rules.indexed) {
        final l = _labelLayer('wmp-${layer.uid}-label-$i', sourceId, sourceLayer, r.cast<String, dynamic>(), layer);
        if (r['filter'] != null) l['filter'] = translateFilter(r['filter']);
        out.layers.add(l);
      }
    }
  }
  return out;
}

Map<String, dynamic> _defaultSymbol(String? geometry) => switch (geometry) {
      'point' => {'type': 'marker', 'shape': 'circle', 'size': 8, 'fill': '#3B82F6', 'stroke': '#FFFFFF', 'stroke_width': 1},
      'line' => {'type': 'line', 'stroke': '#1E3A8A', 'stroke_width': 2},
      _ => {'type': 'fill', 'fill': '#3B82F655', 'stroke': '#1E3A8A', 'stroke_width': 1},
    };

List<StyleClass> _classes(Map style, WmpLayer layer, List<String> notes) {
  final renderer = style['renderer'];
  switch (renderer) {
    case 'single':
      return [StyleClass(null, style['symbol'] as String? ?? '', 'single')];
    case 'categorized':
      final field = style['field'] as String;
      final value = ['to-string', ['get', field]];
      final classes = <StyleClass>[];
      final values = <String>[];
      for (final c in (style['classes'] as List? ?? const [])) {
        final v = '${c['value']}';
        values.add(v);
        classes.add(StyleClass(['==', value, v], c['symbol'] as String, '${c['label']}'));
      }
      final def = style['default'] as Map?;
      if (def != null) {
        classes.add(StyleClass(['!', ['in', value, ['literal', values]]], def['symbol'] as String, '${def['label']}'));
      }
      return classes;
    case 'graduated':
      final v = ['to-number', ['get', (style['field'] as String)]];
      return [
        for (final r in (style['ranges'] as List? ?? const []))
          StyleClass(['all', ['>=', v, r['min']], ['<=', v, r['max']]], r['symbol'] as String, '${r['label']}')
      ];
    case 'rule_based':
      final rules = (style['rules'] as List? ?? const []).cast<Map>();
      final normal = [for (final r in rules) if (r['else'] != true && r['filter'] != null) translateFilter(r['filter'])];
      return [
        for (final r in rules)
          if (r['else'] == true)
            StyleClass(normal.isEmpty ? null : ['!', ['any', ...normal]], r['symbol'] as String, '${r['label'] ?? 'Else'}')
          else
            StyleClass(r['filter'] == null ? null : translateFilter(r['filter']), r['symbol'] as String,
                '${r['label'] ?? 'Rule'}')
      ];
    default:
      notes.add("Layer '${layer.name}': renderer '$renderer' is not supported by this Viewer — default symbol used.");
      return const [StyleClass(null, '', 'default')];
  }
}

/// WMP JSON filter (spec §12) → MapLibre expression.
List<Object?> translateFilter(Object? f) {
  if (f is! List || f.isEmpty) return ['literal', true];
  final op = f[0];
  List<Object?> get(Object? field) => ['get', field];
  switch (op) {
    case '==' || '!=' || '<' || '<=' || '>' || '>=':
      final value = f[2];
      final lhs = value is num ? ['to-number', get(f[1])] : ['to-string', get(f[1])];
      return [op, lhs, value is num ? value : '$value'];
    case 'in' || '!in':
      final values = (f[2] as List).map((v) => '$v').toList();
      final expr = ['in', ['to-string', get(f[1])], ['literal', values]];
      return op == 'in' ? expr : ['!', expr];
    case 'has':
      return ['!=', get(f[1]), null];
    case '!has':
      return ['==', get(f[1]), null];
    case 'all' || 'any':
      return [op, ...f.skip(1).map(translateFilter)];
    case 'none':
      return ['!', ['any', ...f.skip(1).map(translateFilter)]];
    default:
      return ['literal', false];
  }
}

void _symbolLayers(String id, Map<String, Object?> base, Map<String, dynamic> sym, double opacity, WmpLayer layer,
    StyleTranslation out) {
  final symOpacity = ((sym['opacity'] as num?)?.toDouble() ?? 1.0) * opacity;
  String? color(Object? c) => wmpColorToRgba(c, opacity: symOpacity);
  double num_(Object? v, double d) => (v as num?)?.toDouble() ?? d;
  List<double>? dash(Object? d, double width) {
    if (d is! List || d.isEmpty) return null;
    final w = width <= 0 ? 1.0 : width;
    return [for (final v in d) (v as num).toDouble() / w]; // MapLibre dashes are in line-width units
  }

  switch (sym['type']) {
    case 'fill':
      out.layers.add({...base, 'id': '$id-fill', 'type': 'fill', 'paint': {'fill-color': color(sym['fill']) ?? 'rgba(0,0,0,0)'}});
      final width = num_(sym['stroke_width'], 0);
      if (width > 0) {
        out.layers.add({
          ...base,
          'id': '$id-outline',
          'type': 'line',
          'paint': {
            'line-color': color(sym['stroke']) ?? 'rgba(0,0,0,0)',
            'line-width': width,
            if (dash(sym['stroke_dash'], width) != null) 'line-dasharray': dash(sym['stroke_dash'], width),
          },
        });
      }
    case 'line':
      final width = num_(sym['stroke_width'], 1);
      out.layers.add({
        ...base,
        'id': '$id-line',
        'type': 'line',
        'layout': {'line-cap': sym['cap'] ?? 'butt', 'line-join': sym['join'] ?? 'miter'},
        'paint': {
          'line-color': color(sym['stroke']) ?? '#000000',
          'line-width': width,
          if (dash(sym['stroke_dash'], width) != null) 'line-dasharray': dash(sym['stroke_dash'], width),
        },
      });
    case 'marker':
      final size = num_(sym['size'], 8);
      if (sym['icon'] == null && (sym['shape'] ?? 'circle') == 'circle') {
        out.layers.add({
          ...base,
          'id': '$id-circle',
          'type': 'circle',
          'paint': {
            'circle-radius': size / 2,
            'circle-color': color(sym['fill']) ?? '#3B82F6',
            'circle-stroke-color': color(sym['stroke']) ?? 'rgba(0,0,0,0)',
            'circle-stroke-width': num_(sym['stroke_width'], 0),
          },
        });
        // a hidden marker under labels is the usual QGIS annotation layer — not worth a note
        if (size < 1.5 && layer.labelId == null) {
          out.notes.add("Layer '${layer.name}': point symbol is almost invisible (${size.toStringAsFixed(2)} px).");
        }
      } else {
        final imageId = sym['icon'] != null ? 'wmp-icon-${sym['icon']}' : 'wmp-shape-$id';
        out.images.add(MarkerImage(
          id: imageId,
          shape: sym['icon'] == null ? sym['shape'] as String? : null,
          iconAsset: sym['icon'] as String?,
          sizePx: size,
          fill: sym['fill'] as String?,
          stroke: sym['stroke'] as String?,
          strokeWidth: num_(sym['stroke_width'], 0),
        ));
        out.layers.add({
          ...base,
          'id': '$id-icon',
          'type': 'symbol',
          'layout': {'icon-image': imageId, 'icon-allow-overlap': true, 'icon-ignore-placement': true},
          'paint': {'icon-opacity': symOpacity},
        });
      }
    default:
      out.notes.add("Layer '${layer.name}': unknown symbol type '${sym['type']}' — skipped.");
  }
}

Map<String, Object?> _labelLayer(String id, String sourceId, String? sourceLayer, Map<String, dynamic> label, WmpLayer layer) {
  final buffer = label['buffer'] as Map?;
  return {
    'id': id,
    'type': 'symbol',
    'source': sourceId,
    if (sourceLayer != null) 'source-layer': sourceLayer,
    if (layer.minZoom != null) 'minzoom': layer.minZoom,
    if (layer.maxZoom != null) 'maxzoom': layer.maxZoom,
    'metadata': {'wmp:layer': layer.uid, 'wmp:class': 'label'},
    'layout': {
      'text-field': ['to-string', ['coalesce', ['get', label['field']], '']],
      'text-size': (label['font_size'] as num?)?.toDouble() ?? 12,
      'symbol-placement': label['placement'] == 'line' ? 'line' : 'point',
      'text-font': [label['font_weight'] == 'bold' ? 'Open Sans Bold' : 'Open Sans Regular'],
    },
    'paint': {
      'text-color': wmpColorToRgba(label['color']) ?? '#111111',
      if (buffer != null) 'text-halo-color': wmpColorToRgba(buffer['color']) ?? '#FFFFFF',
      if (buffer != null) 'text-halo-width': (buffer['width'] as num?)?.toDouble() ?? 1,
    },
  };
}
