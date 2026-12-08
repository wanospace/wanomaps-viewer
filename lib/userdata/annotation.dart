/// User annotations: markers, drawings and saved measurements. Pure Dart.
///
/// Stored apart from WMP packages (never inside them), one JSON document per project
/// (`userdata/<project uid>/annotations.json`, or `userdata/global/` with no project open).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../app/i18n.dart';
import '../geo/geodesy.dart';

enum AnnotationKind { marker, drawing, measurement }

/// Marker categories. Extensible: a category is just an id + label + default colour/symbol;
/// unknown ids from newer versions are kept and shown as "Custom".
class MarkerCategory {
  const MarkerCategory(this.id, this.label, this.color, this.symbol);
  final String id, label, color, symbol;
}

const kMarkerCategories = [
  MarkerCategory('general', 'General location', '#E53935', 'pin'),
  MarkerCategory('survey', 'Survey point', '#1E88E5', 'triangle'),
  MarkerCategory('building', 'Building', '#6D4C41', 'square'),
  MarkerCategory('observation', 'Observation', '#43A047', 'circle'),
  MarkerCategory('hotspot', 'Hotspot', '#FB8C00', 'star'),
  MarkerCategory('custom', 'Custom', '#8E24AA', 'diamond'),
];

MarkerCategory categoryOf(String id) => kMarkerCategories.firstWhere((c) => c.id == id, orElse: () => kMarkerCategories.last);

const kMarkerSymbols = ['pin', 'circle', 'square', 'triangle', 'diamond', 'star', 'flag'];

/// Picture symbols: a pin in the marker colour with a white sign inside (glyphs in map_images.dart).
/// Ids are stored in the project, so they never change; an id this version does not know is drawn
/// as a plain pin.
const kMarkerIconGroups = <(String, List<String>)>[
  ('Places', ['home', 'building', 'office', 'school', 'hospital', 'mosque', 'church', 'shop', 'food', 'fuel', 'parking', 'toilet', 'camp']),
  ('Nature', ['tree', 'forest', 'grass', 'farm', 'water', 'river', 'peak', 'animal', 'fire', 'flood']),
  ('Transport', ['car', 'truck', 'boat', 'plane', 'road', 'trail', 'gate']),
  ('Work & safety', ['warning', 'danger', 'info', 'question', 'camera', 'view', 'survey', 'tools', 'power', 'tower', 'security', 'medical', 'people', 'trash', 'check', 'cross']),
];

final kMarkerIconIds = {for (final g in kMarkerIconGroups) ...g.$2};

/// Pins and flags stand on their point; other shapes are centred on it.
String markerAnchor(String symbol) => symbol == 'pin' || symbol == 'flag' || kMarkerIconIds.contains(symbol) ? 'bottom' : 'center';
const kAnnotationColors = ['#E53935', '#FB8C00', '#FDD835', '#43A047', '#00897B', '#1E88E5', '#3949AB', '#8E24AA', '#6D4C41', '#212121', '#FFFFFF'];

class Annotation {
  Annotation({
    required this.id,
    required this.kind,
    required this.geometryType, // Point | LineString | Polygon
    required this.coordinates, // [[lon,lat], …]; Polygon: one outer ring, not closed
    this.name = '',
    this.description = '',
    this.notes = '',
    this.category = 'general',
    this.symbol = 'pin',
    this.color = '#E53935',
    this.lineWidth = 3,
    this.fillOpacity = 0.25,
    List<String>? photos,
    Map<String, String>? attributes,
    DateTime? created,
    DateTime? modified,
    Map<String, Object?>? extra,
  })  : created = created ?? DateTime.now(),
        modified = modified ?? DateTime.now(),
        extra = extra ?? {},
        photos = photos ?? [],
        attributes = attributes ?? {};

  final String id;
  final AnnotationKind kind;
  String geometryType;
  List<List<double>> coordinates;
  String name, description, notes, category, symbol, color;
  double lineWidth, fillOpacity;
  List<String> photos; // file names in the project's userdata `photos/` folder
  Map<String, String> attributes; // the user's own fields ("Owner": "PT X"), in the order entered
  final DateTime created;
  DateTime modified;
  final Map<String, Object?> extra; // unknown keys from newer versions are preserved

  List<double> get point => coordinates.first;

  /// Length (lines) or perimeter (polygons) in metres.
  double get length => geometryType == 'Polygon' ? perimeter(coordinates) : lineLength(coordinates);
  double get area => geometryType == 'Polygon' ? ringArea(coordinates) : 0;

  String get displayName => name.trim().isNotEmpty
      ? name
      : switch (kind) {
          AnnotationKind.marker => tr(categoryOf(category).label),
          AnnotationKind.measurement => geometryType == 'Polygon' ? tr('Area measurement') : tr('Distance measurement'),
          AnnotationKind.drawing => switch (geometryType) { 'Point' => tr('Point'), 'LineString' => tr('Line'), _ => tr('Polygon') },
        };

  /// GeoJSON geometry (polygon ring closed).
  Map<String, Object?> get geometry => switch (geometryType) {
        'Point' => {'type': 'Point', 'coordinates': coordinates.first},
        'LineString' => {'type': 'LineString', 'coordinates': coordinates},
        _ => {
            'type': 'Polygon',
            'coordinates': [
              [...coordinates, coordinates.first]
            ]
          },
      };

  Map<String, Object?> toJson() => {
        ...extra,
        'id': id,
        'kind': kind.name,
        'geometry_type': geometryType,
        'coordinates': coordinates,
        'name': name,
        'description': description,
        'notes': notes,
        'category': category,
        'symbol': symbol,
        'color': color,
        'line_width': lineWidth,
        'fill_opacity': fillOpacity,
        if (photos.isNotEmpty) 'photos': photos,
        if (attributes.isNotEmpty) 'attributes': attributes,
        'created': created.toUtc().toIso8601String(),
        'modified': modified.toUtc().toIso8601String(),
      };

  factory Annotation.fromJson(Map<String, dynamic> j) {
    const known = {
      'id', 'kind', 'geometry_type', 'coordinates', 'name', 'description', 'notes', 'category', 'symbol', 'color',
      'line_width', 'fill_opacity', 'created', 'modified', 'photos', 'attributes',
    };
    return Annotation(
      id: '${j['id']}',
      kind: AnnotationKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => AnnotationKind.drawing),
      geometryType: '${j['geometry_type'] ?? 'Point'}',
      coordinates: [
        for (final c in (j['coordinates'] as List? ?? const []))
          [((c as List)[0] as num).toDouble(), (c[1] as num).toDouble()]
      ],
      name: '${j['name'] ?? ''}',
      description: '${j['description'] ?? ''}',
      notes: '${j['notes'] ?? ''}',
      category: '${j['category'] ?? 'general'}',
      symbol: '${j['symbol'] ?? 'pin'}',
      color: '${j['color'] ?? '#E53935'}',
      lineWidth: (j['line_width'] as num?)?.toDouble() ?? 3,
      fillOpacity: (j['fill_opacity'] as num?)?.toDouble() ?? 0.25,
      photos: [for (final x in (j['photos'] as List? ?? const [])) '$x'],
      attributes: {for (final e in (j['attributes'] as Map? ?? const {}).entries) '${e.key}': '${e.value ?? ''}'},
      created: DateTime.tryParse('${j['created']}')?.toLocal(),
      modified: DateTime.tryParse('${j['modified']}')?.toLocal(),
      extra: {for (final e in j.entries) if (!known.contains(e.key)) e.key: e.value},
    );
  }

  /// Measured value of the geometry (length for lines, area for polygons), for map labels.
  String measuredValue() => switch (geometryType) {
        'LineString' => formatDistance(length),
        'Polygon' => formatArea(area),
        _ => '',
      };

  /// Feature for the map source: properties drive the style expressions.
  Map<String, Object?> toFeature() => {
        'type': 'Feature',
        'id': id.hashCode & 0x7fffffff,
        'properties': {
          'ann_id': id,
          'kind': kind.name,
          // lines and polygons show their size too (e.g. "Block A\n1.00 ha"), so it can be read on a printed map
          'name': measuredValue().isEmpty ? displayName : '$displayName\n${measuredValue()}',
          'color': color,
          'icon': markerImageId(symbol, color),
          'anchor': markerAnchor(symbol),
          'width': lineWidth,
          'opacity': fillOpacity,
        },
        'geometry': geometry,
      };
}

String markerImageId(String symbol, String color) => 'mk-$symbol-${color.replaceAll('#', '').toLowerCase()}';

String newId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(1 << 24).toRadixString(36)}';

/// JSON document store. Writes go to a temp file first, then replace the original, so a crash or
/// a full disk never leaves a half-written file.
class AnnotationStore {
  AnnotationStore(this.dir);
  final String dir;

  File get _file => File('$dir${Platform.pathSeparator}annotations.json');

  List<Annotation> load() {
    final f = _file;
    if (!f.existsSync()) return [];
    try {
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      return [for (final a in (j['annotations'] as List? ?? const [])) Annotation.fromJson((a as Map).cast<String, dynamic>())];
    } on FormatException {
      // keep the damaged file for recovery instead of overwriting it with an empty list
      f.copySync('${f.path}.damaged-${DateTime.now().millisecondsSinceEpoch}');
      return [];
    }
  }

  void save(List<Annotation> items) {
    Directory(dir).createSync(recursive: true);
    final tmp = File('${_file.path}.tmp');
    tmp.writeAsStringSync(const JsonEncoder.withIndent(' ').convert({
      'format': 'wanomaps-annotations',
      'version': 1,
      'annotations': [for (final a in items) a.toJson()],
    }));
    tmp.renameSync(_file.path);
  }
}

/// Up to 0.18 every project had its own markers and drawings, so opening a WMP hid what was drawn
/// before. Since 0.19 there is one set ([globalDir]) shown with any project. This moves the old
/// per-project sets into it once: photos are copied (a clashing name gets a suffix), each item keeps
/// its project in `project_uid`, and the old file is renamed `annotations.json.merged` as a backup.
List<Annotation> mergeProjectAnnotations(String projectsRoot, String globalDir) {
  final global = AnnotationStore(globalDir);
  final items = global.load();
  final root = Directory(projectsRoot);
  if (!root.existsSync()) return items;
  final ids = {for (final a in items) a.id};
  var changed = false;
  for (final d in root.listSync().whereType<Directory>()) {
    final uid = d.uri.pathSegments.where((s) => s.isNotEmpty).last;
    if (d.path == Directory(globalDir).path || uid == 'global') continue;
    final store = AnnotationStore(d.path);
    if (!store._file.existsSync()) continue;
    for (final a in store.load()) {
      if (!ids.add(a.id)) continue;
      a.photos = [for (final f in a.photos) _copyPhoto(d.path, globalDir, f)];
      a.extra['project_uid'] ??= uid;
      items.add(a);
    }
    changed = true;
    global.save(items); // saved before the old file is renamed, so nothing is lost on a crash
    store._file.renameSync('${store._file.path}.merged');
  }
  if (changed) global.save(items);
  return items;
}

String _copyPhoto(String fromDir, String toDir, String name) {
  final src = File('$fromDir${Platform.pathSeparator}photos${Platform.pathSeparator}$name');
  if (!src.existsSync()) return name;
  final photos = Directory('$toDir${Platform.pathSeparator}photos')..createSync(recursive: true);
  var target = name;
  var dst = File('${photos.path}${Platform.pathSeparator}$target');
  for (var i = 2; dst.existsSync() && dst.lengthSync() != src.lengthSync(); i++) {
    final dot = name.lastIndexOf('.');
    target = dot < 0 ? '${name}_$i' : '${name.substring(0, dot)}_$i${name.substring(dot)}';
    dst = File('${photos.path}${Platform.pathSeparator}$target');
  }
  if (!dst.existsSync()) src.copySync(dst.path);
  return target;
}

Map<String, Object?> featureCollection(Iterable<Map<String, Object?>> features) =>
    {'type': 'FeatureCollection', 'features': features.toList()};
