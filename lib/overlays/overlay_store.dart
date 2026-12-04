import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfx/pdfx.dart' as pdfx;

import '../pdf/geopdf.dart';
import 'geo_parsers.dart';
import 'overlay_item.dart';

export 'overlay_item.dart';

/// Long side of a rendered GeoPDF map frame. 4096 px keeps one GPU texture on every device.
const kGeoPdfMaxPixels = 4096;

class OverlayStore {
  OverlayStore(this.root);
  final String root;

  List<OverlayItem> list() {
    final d = Directory(root);
    if (!d.existsSync()) return [];
    final out = <OverlayItem>[];
    for (final sub in d.listSync().whereType<Directory>()) {
      final f = File(p.join(sub.path, 'overlay.json'));
      if (!f.existsSync()) continue;
      try {
        out.add(OverlayItem(sub.path, jsonDecode(f.readAsStringSync()) as Map<String, dynamic>));
      } on FormatException {
        // damaged entry: ignored
      }
    }
    out.sort((a, b) => (b.importedAt ?? DateTime(0)).compareTo(a.importedAt ?? DateTime(0)));
    return out;
  }

  void remove(OverlayItem item) => Directory(item.dir).deleteSync(recursive: true);

  /// Saves the drawing order chosen in the layer panel ([bottomFirst]: first is drawn lowest).
  void setDrawOrder(List<OverlayItem> bottomFirst) {
    for (final (i, o) in bottomFirst.indexed) {
      o.json['draw_order'] = i;
      _writeMeta(o.dir, o.json);
    }
  }

  String _newDir() {
    final id = '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(1 << 20).toRadixString(36)}';
    final dir = p.join(root, id);
    Directory(dir).createSync(recursive: true);
    return dir;
  }

  void _writeMeta(String dir, Map<String, Object?> json) =>
      File(p.join(dir, 'overlay.json')).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(json));

  /// KML / KMZ / GPX / GeoJSON. Parsing runs in a background isolate.
  Future<OverlayItem> importVector(String path) async {
    final name = p.basename(path);
    final parsed = await Isolate.run(() => parseGeoFile(name, File(path).readAsBytesSync()));
    final dir = _newDir();
    final id = p.basename(dir);
    for (final (i, f) in parsed.features.indexed) {
      (f['properties'] as Map)['ovl_id'] = id;
      (f['properties'] as Map)['ovl_fid'] = i;
      f['id'] = i;
    }
    File(p.join(dir, 'data.geojson')).writeAsStringSync(jsonEncode(parsed.collection));
    final b = parsed.bbox;
    final json = <String, Object?>{
      'id': id,
      'name': p.basenameWithoutExtension(path),
      'kind': OverlayKind.vector.name,
      'source_file': name,
      'imported_at': DateTime.now().toUtc().toIso8601String(),
      'features': parsed.features.length,
      'geometry_kinds': parsed.geometryKinds.toList(),
      'color': kOverlayColors[list().length % kOverlayColors.length],
      'notes': parsed.notes,
      if (b != null) 'bbox': {'west': b.west, 'south': b.south, 'east': b.east, 'north': b.north},
    };
    _writeMeta(dir, json);
    return OverlayItem(dir, json);
  }

  /// PDF: georeferenced maps are rendered once (map frame only, ≤ 4096 px JPEG) and placed on the
  /// map; other PDFs are kept as documents for the in-app reader.
  Future<OverlayItem> importPdf(String path) async {
    final name = p.basename(path);
    final info = await Isolate.run(() => readGeoPdf(File(path).readAsBytesSync()));
    final dir = _newDir();
    final id = p.basename(dir);
    File(path).copySync(p.join(dir, 'document.pdf'));
    final json = <String, Object?>{
      'id': id,
      'name': p.basenameWithoutExtension(path),
      'source_file': name,
      'imported_at': DateTime.now().toUtc().toIso8601String(),
      'pages': info.pageCount,
      'notes': info.notes,
    };
    final vp = info.primary;
    if (vp == null) {
      json['kind'] = OverlayKind.pdf.name;
      _writeMeta(dir, json);
      return OverlayItem(dir, json);
    }
    try {
      await _renderFrame(p.join(dir, 'document.pdf'), vp, p.join(dir, 'map.jpg'));
    } catch (e) {
      Directory(dir).deleteSync(recursive: true);
      rethrow;
    }
    final lons = vp.corners.map((c) => c[0]), lats = vp.corners.map((c) => c[1]);
    json
      ..['kind'] = OverlayKind.geopdf.name
      ..['corners'] = vp.corners
      ..['page'] = vp.pageIndex + 1
      ..['bbox'] = {'west': lons.reduce(math.min), 'south': lats.reduce(math.min), 'east': lons.reduce(math.max), 'north': lats.reduce(math.max)};
    _writeMeta(dir, json);
    return OverlayItem(dir, json);
  }

  Future<void> _renderFrame(String pdfPath, GeoViewport vp, String out) async {
    final doc = await pdfx.PdfDocument.openFile(pdfPath);
    try {
      final page = await doc.getPage(vp.pageIndex + 1);
      try {
        final mediaW = vp.mediaBox[2] - vp.mediaBox[0], mediaH = vp.mediaBox[3] - vp.mediaBox[1];
        final frameW = vp.bbox[2] - vp.bbox[0], frameH = vp.bbox[3] - vp.bbox[1];
        final scale = kGeoPdfMaxPixels / math.max(frameW, frameH);
        // virtual full-page raster; only the map frame (crop) is actually allocated and rendered
        final fullW = mediaW * scale, fullH = mediaH * scale;
        final crop = Rect.fromLTWH(
          (vp.bbox[0] - vp.mediaBox[0]) / mediaW * fullW,
          (vp.mediaBox[3] - vp.bbox[3]) / mediaH * fullH,
          frameW / mediaW * fullW,
          frameH / mediaH * fullH,
        );
        final img = await page.render(
          width: fullW,
          height: fullH,
          cropRect: crop,
          format: pdfx.PdfPageImageFormat.jpeg,
          backgroundColor: '#FFFFFF',
          quality: 85,
        );
        if (img == null) throw StateError('The PDF page could not be rendered.');
        File(out).writeAsBytesSync(Uint8List.fromList(img.bytes));
      } finally {
        await page.close();
      }
    } finally {
      await doc.close();
    }
  }
}

final overlayStoreProvider = FutureProvider<OverlayStore>((ref) async {
  final docs = await getApplicationDocumentsDirectory();
  final root = p.join(docs.path, 'wanomaps', 'overlays');
  Directory(root).createSync(recursive: true);
  return OverlayStore(root);
});

final overlaysProvider = FutureProvider<List<OverlayItem>>((ref) async => (await ref.watch(overlayStoreProvider.future)).list());

/// Overlay ids hidden on the map in this session.
class HiddenOverlays extends Notifier<Set<String>> {
  @override
  Set<String> build() => {};
  void toggle(String id, bool visible) => state = visible ? ({...state}..remove(id)) : {...state, id};
}

final hiddenOverlaysProvider = NotifierProvider<HiddenOverlays, Set<String>>(HiddenOverlays.new);

/// Opacity chosen in the layer panel, by WMP layer uid or overlay id (missing = 100 %), for this session.
final layerOpacityProvider = StateProvider<Map<String, double>>((ref) => {});

/// Where the map should zoom next: an overlay id and its [west, south, east, north].
/// Consumed and cleared by the map that contains that overlay (a map being replaced ignores it).
typedef FocusRequest = ({String id, List<double> bounds});
final focusBoundsProvider = StateProvider<FocusRequest?>((ref) => null);
