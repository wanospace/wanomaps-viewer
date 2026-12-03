/// Imported non-project files (pure Dart model).
library;

import 'package:path/path.dart' as p;

import '../wmp/wmp_manifest.dart' show BBox;

/// Files the user opened besides .wmp projects: GPS/GIS data (drawn on top of the map),
/// georeferenced PDF maps (drawn as an image under project layers) and plain PDF documents.
enum OverlayKind { vector, geopdf, pdf }

const kOverlayColors = ['#E53935', '#1E88E5', '#8E24AA', '#F4511E', '#00897B', '#FDD835', '#6D4C41', '#D81B60'];

class OverlayItem {
  OverlayItem(this.dir, this.json);
  final String dir;
  final Map<String, dynamic> json;

  String get id => '${json['id']}';
  String get name => '${json['name']}';
  OverlayKind get kind => OverlayKind.values.byName(json['kind'] as String);
  String get sourceFile => '${json['source_file'] ?? ''}';
  String get color => json['color'] as String? ?? kOverlayColors.first;
  int get featureCount => (json['features'] as num?)?.toInt() ?? 0;
  int get pageCount => (json['pages'] as num?)?.toInt() ?? 0;
  List<String> get notes => [for (final n in (json['notes'] as List? ?? const [])) '$n'];
  BBox? get bbox => BBox.fromJson(json['bbox']);
  List<List<double>>? get corners => (json['corners'] as List?)
      ?.map((c) => [for (final v in c as List) (v as num).toDouble()])
      .toList();
  DateTime? get importedAt => DateTime.tryParse('${json['imported_at']}');
  String get geojsonPath => p.join(dir, 'data.geojson');
  String get imagePath => p.join(dir, 'map.jpg');
  String get pdfPath => p.join(dir, 'document.pdf');
  bool get onMap => kind != OverlayKind.pdf;
}

