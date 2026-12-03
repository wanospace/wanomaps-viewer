import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'basemaps.dart';

/// Offline raster basemaps (MBTiles) opened by the user. Stored as
/// `documents/wanomaps/basemaps/<id>/tiles.mbtiles` + `basemap.json`.
class OfflineBasemapStore {
  OfflineBasemapStore(this.root);
  final String root;

  List<OfflineBasemap> list() {
    final d = Directory(root);
    if (!d.existsSync()) return [];
    return [
      for (final sub in d.listSync().whereType<Directory>())
        if (_read(sub.path) case final b?) b
    ]..sort((a, b) => a.name.compareTo(b.name));
  }

  OfflineBasemap? _read(String dir) {
    final f = File(p.join(dir, 'basemap.json'));
    final tiles = p.join(dir, 'tiles.mbtiles');
    if (!f.existsSync() || !File(tiles).existsSync()) return null;
    try {
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      return OfflineBasemap(
        id: p.basename(dir),
        name: '${j['name']}',
        path: tiles,
        minZoom: (j['minzoom'] as num?)?.toInt() ?? 0,
        maxZoom: (j['maxzoom'] as num?)?.toInt() ?? 18,
        attribution: '${j['attribution'] ?? ''}',
      );
    } on FormatException {
      return null;
    }
  }

  /// Validate and copy an MBTiles file. Only raster tiles (png/jpg/webp) can be a basemap: vector
  /// MBTiles need a style, which a plain file does not carry.
  OfflineBasemap import(String path) {
    final meta = <String, String>{};
    int? minZ, maxZ;
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      try {
        for (final r in db.select('SELECT name, value FROM metadata')) {
          meta['${r['name']}'] = '${r['value']}';
        }
      } on SqliteException {
        throw const FormatException('This file is not an MBTiles tileset (no metadata table).');
      }
      final z = db.select('SELECT MIN(zoom_level) AS a, MAX(zoom_level) AS b, COUNT(*) AS n FROM tiles').first;
      if ((z['n'] as int? ?? 0) == 0) throw const FormatException('This MBTiles file contains no tiles.');
      minZ = z['a'] as int?;
      maxZ = z['b'] as int?;
    } finally {
      db.dispose();
    }
    final format = (meta['format'] ?? '').toLowerCase();
    if (format == 'pbf' || format == 'mvt') {
      throw const FormatException('This is a vector MBTiles file. Only raster tiles (PNG/JPEG) can be used as an offline basemap.');
    }
    final id = '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(1 << 16).toRadixString(36)}';
    final dir = Directory(p.join(root, id))..createSync(recursive: true);
    try {
      File(path).copySync(p.join(dir.path, 'tiles.mbtiles'));
      File(p.join(dir.path, 'basemap.json')).writeAsStringSync(jsonEncode({
        'name': (meta['name'] ?? '').trim().isEmpty ? p.basenameWithoutExtension(path) : meta['name'],
        'minzoom': int.tryParse(meta['minzoom'] ?? '') ?? minZ ?? 0,
        'maxzoom': int.tryParse(meta['maxzoom'] ?? '') ?? maxZ ?? 18,
        'attribution': meta['attribution'] ?? '',
        'source_file': p.basename(path),
        'imported_at': DateTime.now().toUtc().toIso8601String(),
      }));
    } catch (_) {
      dir.deleteSync(recursive: true);
      rethrow;
    }
    return _read(dir.path)!;
  }

  void remove(OfflineBasemap b) => Directory(p.dirname(b.path)).deleteSync(recursive: true);
}

final offlineBasemapStoreProvider = FutureProvider<OfflineBasemapStore>((ref) async {
  final docs = await getApplicationDocumentsDirectory();
  return OfflineBasemapStore(p.join(docs.path, 'wanomaps', 'basemaps'));
});

final offlineBasemapsProvider = FutureProvider<List<OfflineBasemap>>((ref) async => (await ref.watch(offlineBasemapStoreProvider.future)).list());
