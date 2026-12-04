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
  List<List<double>>? get corners {
    final c = (json['corners'] as List?)?.map((c) => [for (final v in c as List) (v as num).toDouble()]).toList();
    return c == null ? null : northUpCorners(c);
  }
  DateTime? get importedAt => DateTime.tryParse('${json['imported_at']}');
  String get geojsonPath => p.join(dir, 'data.geojson');
  String get imagePath => p.join(dir, 'map.jpg');
  String get pdfPath => p.join(dir, 'document.pdf');
  bool get onMap => kind != OverlayKind.pdf;
  int? get drawOrder => (json['draw_order'] as num?)?.toInt(); // set in the layer panel; 0 = bottom
}

/// Overlays in drawing order, bottom first: by the order set in the layer panel, then as listed.
/// Files never ordered (new imports) go on top.
List<OverlayItem> inDrawingOrder(List<OverlayItem> items) {
  final index = {for (final (i, o) in items.indexed) o.id: i};
  return [...items]..sort((a, b) {
      final c = (a.drawOrder ?? 1 << 30).compareTo(b.drawOrder ?? 1 << 30);
      return c != 0 ? c : index[a.id]!.compareTo(index[b.id]!);
    });
}


/// Image corners [TL, TR, BR, BL] as [lon, lat]. A real map is never mirrored: if the corners describe
/// a mirror image (right × up has a negative sign), the frame was read upside down — swap top and bottom.
/// Also repairs GeoPDFs imported by 0.2/0.3.0, which stored such corners.
List<List<double>> northUpCorners(List<List<double>> c) {
  if (c.length != 4) return c;
  final rx = c[1][0] - c[0][0], ry = c[1][1] - c[0][1]; // TL → TR
  final ux = c[0][0] - c[3][0], uy = c[0][1] - c[3][1]; // BL → TL
  return rx * uy - ry * ux < 0 ? [c[3], c[2], c[1], c[0]] : c;
}
