/// Read-only access to the package GeoPackage (spec §6.1). Pure Dart + sqlite3 (FFI).
///
/// Writing is never attempted: GDAL's R-tree triggers call ST_* functions plain SQLite lacks.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import 'gpkg_geometry.dart';
import 'simplify.dart';
import 'wmp_issue.dart';
import 'wmp_manifest.dart';

class FeatureRecord {
  const FeatureRecord(this.wmpFid, this.attributes, this.geometry);
  final int wmpFid;
  final Map<String, Object?> attributes; // every schema field, raw SQLite values
  final GpkgGeometry geometry;
}

class GeoJsonExportStats {
  GeoJsonExportStats(this.features, this.verticesIn, this.verticesOut, this.emptyGeometries);
  final int features, verticesIn, verticesOut, emptyGeometries;
}

class GpkgReader {
  GpkgReader(String path) : _db = sqlite3.open(path, mode: OpenMode.readOnly);

  final Database _db;

  /// Statements of iterators that were abandoned before the end (e.g. `.first`); a lazy
  /// generator's `finally` never runs then, so they are closed here.
  final Set<PreparedStatement> _open = {};

  static String _q(String identifier) => '"${identifier.replaceAll('"', '""')}"';

  void close() {
    for (final s in _open) {
      s.close();
    }
    _open.clear();
    _db.close();
  }

  List<String> columns(String table) => [for (final r in _db.select('PRAGMA table_info(${_q(table)})')) r['name'] as String];

  int count(String table) => _db.select('SELECT COUNT(*) AS n FROM ${_q(table)}').first['n'] as int;

  /// Verify that a layer's table matches its manifest entry (Viewer-side integrity check).
  List<WmpIssue> verifyLayer(WmpLayer layer) {
    final issues = <WmpIssue>[];
    final table = layer.table;
    if (table == null) return [WmpIssue(WmpSeverity.error, 'gpkg.table_missing', "Layer '${layer.name}': no table")];
    final exists = _db.select("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", [table]).isNotEmpty;
    if (!exists) return [WmpIssue(WmpSeverity.error, 'gpkg.table_missing', "Layer '${layer.name}': table $table missing")];
    final cols = columns(table).toSet();
    for (final f in layer.fields) {
      if (!cols.contains(f.name)) {
        issues.add(WmpIssue(WmpSeverity.error, 'gpkg.field_missing', "Layer '${layer.name}': field '${f.name}' missing"));
      }
    }
    final n = count(table);
    if (layer.featureCount != null && n != layer.featureCount) {
      issues.add(WmpIssue(WmpSeverity.error, 'gpkg.count_mismatch',
          "Layer '${layer.name}': $n features, manifest says ${layer.featureCount}"));
    }
    return issues;
  }

  FeatureRecord _record(Row row, WmpLayer layer, {bool geometry = true}) {
    final attrs = <String, Object?>{for (final f in layer.fields) f.name: row[f.name]};
    final blob = geometry && layer.isVector ? row['geom'] : null;
    return FeatureRecord(row['wmp_fid'] as int, attrs, geometry ? parseGpkgGeometry(blob as Uint8List?) : empty);
  }

  String _selectList(WmpLayer layer, {bool geometry = true}) =>
      ['wmp_fid', ...layer.fields.map((f) => _q(f.name)), if (geometry && layer.isVector) 'geom'].join(', ');

  FeatureRecord? byWmpFid(WmpLayer layer, int wmpFid) {
    final rs = _db.select('SELECT ${_selectList(layer)} FROM ${_q(layer.table!)} WHERE wmp_fid = ?', [wmpFid]);
    return rs.isEmpty ? null : _record(rs.first, layer);
  }

  /// Features whose feature-key value equals [key] (document links, spec §6.3).
  List<FeatureRecord> byKey(WmpLayer layer, String key) {
    final rs = _db.select(
        'SELECT ${_selectList(layer, geometry: false)} FROM ${_q(layer.table!)} WHERE CAST(${_q(layer.featureKey)} AS TEXT) = ?',
        [key]);
    return [for (final r in rs) _record(r, layer, geometry: false)];
  }

  Iterable<FeatureRecord> all(WmpLayer layer, {bool geometry = true}) sync* {
    final stmt = _db.prepare('SELECT ${_selectList(layer, geometry: geometry)} FROM ${_q(layer.table!)} ORDER BY wmp_fid');
    _open.add(stmt);
    try {
      final cursor = stmt.selectCursor();
      while (cursor.moveNext()) {
        yield _record(cursor.current, layer, geometry: geometry);
      }
    } finally {
      if (_open.remove(stmt)) stmt.close();
    }
  }

  /// Simple attribute search (case-insensitive substring over text fields).
  List<FeatureRecord> search(WmpLayer layer, String text, {int limit = 50}) {
    final textFields = layer.fields.where((f) => f.type == 'string').map((f) => _q(f.name)).toList();
    if (textFields.isEmpty || text.trim().isEmpty) return const [];
    final where = textFields.map((f) => '$f LIKE ?').join(' OR ');
    final rs = _db.select('SELECT ${_selectList(layer, geometry: false)} FROM ${_q(layer.table!)} WHERE $where LIMIT $limit',
        List.filled(textFields.length, '%${text.trim()}%'));
    return [for (final r in rs) _record(r, layer, geometry: false)];
  }

  /// Write a GeoJSON display copy of a vector layer (streamed, never all in memory).
  /// Properties: `wmp_fid`, `wmp_layer` (for identify) + [propertyFields] (those needed for styling/labels).
  /// Lines/polygons are simplified with [tolerance] degrees (0 = exact).
  GeoJsonExportStats writeGeoJson(WmpLayer layer, String outPath, {Set<String> propertyFields = const {}, double tolerance = 0}) {
    final sink = File(outPath).openSync(mode: FileMode.write);
    var n = 0, vin = 0, vout = 0, emptyCount = 0;
    sink.writeStringSync('{"type":"FeatureCollection","features":[');
    for (final rec in all(layer)) {
      if (rec.geometry.isEmpty) {
        emptyCount++; // attribute-only feature: kept in the GeoPackage, nothing to draw
        continue;
      }
      vin += rec.geometry.vertexCount;
      final g = tolerance > 0 ? simplifyGeometry(rec.geometry, tolerance) : rec.geometry;
      vout += g.vertexCount;
      final props = <String, Object?>{'wmp_fid': rec.wmpFid, 'wmp_layer': layer.uid};
      for (final f in propertyFields) {
        final v = rec.attributes[f];
        props[f] = v is Uint8List ? null : v;
      }
      if (n > 0) sink.writeStringSync(',');
      sink.writeStringSync(jsonEncode({'type': 'Feature', 'id': rec.wmpFid, 'properties': props, 'geometry': g.toGeoJson()}));
      n++;
    }
    sink.writeStringSync(']}');
    sink.closeSync();
    return GeoJsonExportStats(n, vin, vout, emptyCount);
  }
}
