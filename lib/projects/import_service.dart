/// Import a `.wmp` into the on-device project library. Pure Dart (runs in a background isolate).
///
/// Layout per project: `library/project_uid/`
///   project.json            library summary + import report
///   manifest.json, styles.json
///   data/vectors.gpkg       extracted, checksum-verified (attributes, identify, search)
///   `display/<layer>.geojson` display copies for the map (simplified when very detailed)
///   data/tiles/*.mbtiles    raster tilesets
///   documents/*, thumbnails/project.png
/// The original .wmp file is never modified.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../wmp/gpkg_reader.dart';
import '../wmp/wmp_archive.dart';
import '../wmp/wmp_issue.dart';
import '../wmp/wmp_manifest.dart';

enum ImportStatus { loaded, skipped, error }

class ImportItem {
  const ImportItem(this.component, this.status, this.message);
  final String component, message;
  final ImportStatus status;

  Map<String, String> toJson() => {'component': component, 'status': status.name, 'message': message};
  static ImportItem fromJson(Map j) =>
      ImportItem('${j['component']}', ImportStatus.values.byName('${j['status']}'), '${j['message']}');
}

class ImportResult {
  ImportResult(this.projectDir, this.items, {this.projectUid});
  final String? projectDir, projectUid;
  final List<ImportItem> items;
  bool get success => projectDir != null && !items.any((i) => i.component == 'Package' && i.status == ImportStatus.error);
}

/// Above this many vertices a layer's display copy is simplified (~1 m tolerance).
const int kSimplifyVertexThreshold = 50000;
const double kSimplifyTolerance = 1e-5;

typedef ImportProgress = void Function(double fraction, String step);

Future<ImportResult> importWmp(String wmpPath, String libraryDir, {ImportProgress? progress}) async {
  final items = <ImportItem>[];
  void add(String c, ImportStatus s, String m) => items.add(ImportItem(c, s, m));
  progress?.call(0.02, 'Opening package');
  final WmpArchive archive;
  try {
    archive = WmpArchive.open(wmpPath);
  } on WmpException catch (e) {
    add('Package', ImportStatus.error, e.message);
    return ImportResult(null, items);
  }
  try {
    for (final issue in archive.issues) {
      add('Package', issue.isError ? ImportStatus.error : ImportStatus.skipped, issue.message);
    }
    // A bad uid would become a folder or file name ("..", "../userdata"): never import it.
    if (archive.issues.any((i) => i.code == 'manifest.version' || i.code == 'manifest.uid')) return ImportResult(null, items);
    final m = archive.manifest;
    final dir = p.join(libraryDir, m.projectUid.isEmpty ? 'unknown' : m.projectUid);
    final tmp = '$dir.importing';
    if (Directory(tmp).existsSync()) Directory(tmp).deleteSync(recursive: true);
    Directory(tmp).createSync(recursive: true);

    File(p.join(tmp, 'manifest.json')).writeAsStringSync(jsonEncode(m.raw));
    File(p.join(tmp, 'styles.json')).writeAsStringSync(jsonEncode(archive.styles));

    // ---- vectors
    final vectorLayers = m.layers.where((l) => l.isVector || l.isTable).toList();
    GpkgReader? gpkg;
    if (vectorLayers.isNotEmpty) {
      progress?.call(0.1, 'Extracting vector data');
      try {
        final gpkgPath = await archive.extract(vectorLayers.first.assetPath!, tmp);
        gpkg = GpkgReader(gpkgPath);
      } on WmpException catch (e) {
        add('Vector data', ImportStatus.error, e.message);
      } on SqliteException catch (e) {
        add('Vector data', ImportStatus.error, 'GeoPackage cannot be opened: ${e.message}');
      }
    }
    Directory(p.join(tmp, 'display')).createSync();
    final fieldsUsed = _styleFields(archive.styles);
    var done = 0;
    for (final layer in m.layers) {
      done++;
      progress?.call(0.1 + 0.7 * done / m.layers.length, 'Preparing ${layer.name}');
      final name = "Layer '${layer.name}'";
      if (!layer.isKnownKind) {
        add(name, ImportStatus.skipped, "Unsupported layer kind '${layer.kind}'.");
        continue;
      }
      if (layer.isRasterTiles) {
        final ts = m.tileset(layer.tilesetUid ?? '');
        if (ts == null) {
          add(name, ImportStatus.error, 'Tileset missing.');
          continue;
        }
        try {
          final path = await archive.extract(ts.assetPath, tmp);
          final tiles = _mbtilesCount(path);
          add(name, tiles > 0 ? ImportStatus.loaded : ImportStatus.error,
              'Offline tiles: $tiles tiles, zoom ${ts.minZoom}–${ts.maxZoom}${ts.sparse ? ' (empty tiles omitted)' : ''}.');
        } on Object catch (e) {
          add(name, ImportStatus.error, 'Tiles cannot be read: $e');
        }
        continue;
      }
      if (layer.kind == 'vector_tiles') {
        add(name, ImportStatus.skipped, 'Vector tilesets are not supported by this Viewer version yet.');
        continue;
      }
      if (gpkg == null) {
        add(name, ImportStatus.error, 'Vector data unavailable.');
        continue;
      }
      final problems = gpkg.verifyLayer(layer);
      if (problems.any((i) => i.isError)) {
        add(name, ImportStatus.error, problems.map((i) => i.message).join(' '));
        continue;
      }
      if (layer.isTable) {
        add(name, ImportStatus.loaded, 'Attribute table, ${layer.featureCount} rows (no map geometry).');
        continue;
      }
      // display copy: exact first pass decides whether simplification is needed
      final out = p.join(tmp, 'display', '${layer.uid}.geojson');
      final props = {...fieldsUsed[layer.styleId] ?? <String>{}, ...fieldsUsed[layer.labelId] ?? <String>{}}
          .where((f) => layer.fields.any((x) => x.name == f))
          .toSet();
      var stats = gpkg.writeGeoJson(layer, out, propertyFields: props);
      var note = '';
      if (layer.geometryType != 'point' && stats.verticesIn > kSimplifyVertexThreshold) {
        stats = gpkg.writeGeoJson(layer, out, propertyFields: props, tolerance: kSimplifyTolerance);
        note = ' Display copy simplified (~1 m): ${stats.verticesIn} → ${stats.verticesOut} vertices; '
            'attributes and identify use the full data.';
      }
      final empties = stats.emptyGeometries > 0 ? ' ${stats.emptyGeometries} feature(s) without geometry (attributes only).' : '';
      final labels = _qgisLabelsMissing(archive, m, layer)
          ? ' Labels are switched on in QGIS but are not in this package — export it again with WanoMaps '
              'Builder 0.7.0 or later to see them.'
          : '';
      add(name, ImportStatus.loaded, '${layer.geometryType}, ${stats.features} features drawn.$note$empties$labels');
    }
    gpkg?.close();

    // ---- documents, thumbnail
    for (final d in m.documents) {
      try {
        await archive.extract(d.assetPath, tmp);
        add("Document '${d.title}'", ImportStatus.loaded, '${d.links.length} link(s), ${d.mediaType}.');
      } on Object catch (e) {
        add("Document '${d.title}'", ImportStatus.error, '$e');
      }
    }
    for (final asset in m.assets.where((a) => a.path.startsWith('styles/icons/'))) {
      try {
        await archive.extract(asset.path, tmp);
      } on Object catch (e) {
        add('Marker icon', ImportStatus.error, '${asset.path}: $e');
      }
    }
    if (m.thumbnailPath != null && archive.has(m.thumbnailPath!)) {
      await archive.extract(m.thumbnailPath!, tmp);
    }

    // ---- summary + atomic swap into the library
    final summary = {
      'uid': m.projectUid,
      'name': m.projectName,
      'description': m.projectDescription,
      'author': m.projectAuthor,
      'format_version': m.formatVersion,
      'generator': m.generator,
      'layers': m.layers.length,
      'features': m.layers.fold<int>(0, (s, l) => s + (l.featureCount ?? 0)),
      'documents': m.documents.length,
      'tilesets': m.tilesets.length,
      'source_crs': m.sourceProjectCrs,
      'package_size': File(wmpPath).lengthSync(),
      'source_file': p.basename(wmpPath),
      'imported_at': DateTime.now().toUtc().toIso8601String(),
      'last_opened': null,
      'thumbnail': m.thumbnailPath,
      'report': [for (final i in items) i.toJson()],
    };
    // a package with errors is reported but never installed (nor does it replace a good copy)
    if (items.any((i) => i.component == 'Package' && i.status == ImportStatus.error)) {
      Directory(tmp).deleteSync(recursive: true);
      return ImportResult(null, items);
    }
    File(p.join(tmp, 'project.json')).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(summary));
    if (Directory(dir).existsSync()) Directory(dir).deleteSync(recursive: true);
    Directory(tmp).renameSync(dir);
    progress?.call(1.0, 'Done');
    return ImportResult(dir, items, projectUid: m.projectUid);
  } finally {
    archive.close();
  }
}

/// True when the layer's QGIS style has labels switched on but the package carries no portable
/// label for it (packages from Builder < 0.7.0 dropped rule-based labels).
bool _qgisLabelsMissing(WmpArchive archive, WmpManifest m, WmpLayer layer) {
  if (layer.labelId != null && archive.styles['labels'] is Map && (archive.styles['labels'] as Map).containsKey(layer.labelId)) {
    return false;
  }
  final raw = (m.raw['layers'] as List?)?.whereType<Map>().where((l) => l['uid'] == layer.uid).firstOrNull;
  final qml = raw?['qgis_style'];
  if (qml is! String || !archive.has(qml)) return false;
  try {
    final text = utf8.decode(archive.readBytes(qml)!, allowMalformed: true);
    return text.contains('labelsEnabled="1"') && text.contains('<labeling');
  } on Object {
    return false;
  }
}

int _mbtilesCount(String path) {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    return db.select('SELECT COUNT(*) AS n FROM tiles').first['n'] as int;
  } finally {
    db.close();
  }
}

/// Fields each style/label needs as GeoJSON properties: {styleOrLabelId: {fields}}.
Map<String, Set<String>> _styleFields(Map<String, dynamic> styles) {
  final out = <String, Set<String>>{};
  void filterFields(Object? f, Set<String> into) {
    if (f is! List || f.isEmpty) return;
    if (const {'all', 'any', 'none'}.contains(f[0])) {
      for (final sub in f.skip(1)) {
        filterFields(sub, into);
      }
    } else if (f.length > 1 && f[1] is String) {
      into.add(f[1] as String);
    }
  }

  (styles['styles'] as Map? ?? const {}).forEach((id, s) {
    final fields = <String>{};
    if (s is Map) {
      if (s['field'] is String) fields.add(s['field'] as String);
      for (final r in (s['rules'] as List? ?? const [])) {
        filterFields((r as Map)['filter'], fields);
      }
    }
    out['$id'] = fields;
  });
  (styles['labels'] as Map? ?? const {}).forEach((id, l) {
    if (l is! Map) return;
    final fields = <String>{if (l['field'] is String) l['field'] as String};
    for (final r in (l['rules'] as List? ?? const [])) {
      if (r is! Map) continue;
      if (r['field'] is String) fields.add(r['field'] as String);
      filterFields(r['filter'], fields);
    }
    out['$id'] = fields;
  });
  return out;
}

/// Read a project's manifest back from the library.
WmpManifest loadManifest(String projectDir) {
  final json = jsonDecode(File(p.join(projectDir, 'manifest.json')).readAsStringSync()) as Map<String, dynamic>;
  return WmpManifest.parse(json).$1;
}

Map<String, dynamic> loadStyles(String projectDir) =>
    jsonDecode(File(p.join(projectDir, 'styles.json')).readAsStringSync()) as Map<String, dynamic>;
