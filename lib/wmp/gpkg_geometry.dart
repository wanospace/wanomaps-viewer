/// GeoPackage binary geometry (GPKG header + WKB) → GeoJSON-like structures. Pure Dart.
///
/// Handles: header endianness, envelope codes 0–4, the *empty* flag (GDAL writes features without
/// geometry as empty geometries — audit C4), ISO and EWKB dimension codes (Z/M/ZM; extra ordinates
/// are dropped), Point/LineString/Polygon/Multi*/GeometryCollection.
library;

import 'dart:typed_data';

import 'wmp_issue.dart';

const _envelopeDoubles = {0: 0, 1: 4, 2: 6, 3: 6, 4: 8};

class GpkgGeometry {
  const GpkgGeometry(this.type, this.coordinates, {this.srsId = 4326, this.geometries = const []});

  /// GeoJSON type name: Point, LineString, Polygon, MultiPoint, MultiLineString, MultiPolygon,
  /// GeometryCollection — or `Empty`.
  final String type;
  final Object? coordinates;
  final int srsId;
  final List<GpkgGeometry> geometries;

  bool get isEmpty => type == 'Empty';

  Map<String, Object?>? toGeoJson() {
    if (isEmpty) return null;
    if (type == 'GeometryCollection') {
      return {'type': type, 'geometries': [for (final g in geometries) g.toGeoJson()]};
    }
    return {'type': type, 'coordinates': coordinates};
  }

  /// Number of vertices (used to decide simplification).
  int get vertexCount {
    int count(Object? c) => c is List && c.isNotEmpty && c.first is num ? 1 : (c is List ? c.fold(0, (s, e) => s + count(e)) : 0);
    return type == 'GeometryCollection' ? geometries.fold(0, (s, g) => s + g.vertexCount) : count(coordinates);
  }
}

const empty = GpkgGeometry('Empty', null);

/// Parse a GeoPackage geometry blob. Throws [WmpException] on malformed input; returns [empty]
/// for NULL/empty geometries.
GpkgGeometry parseGpkgGeometry(Uint8List? blob) {
  if (blob == null || blob.isEmpty) return empty;
  if (blob.length < 8 || blob[0] != 0x47 || blob[1] != 0x50) {
    throw WmpException('Not a GeoPackage geometry (missing GP magic)');
  }
  final flags = blob[3];
  final headerEndian = (flags & 0x01) == 1 ? Endian.little : Endian.big;
  final envelopeCode = (flags >> 1) & 0x07;
  final isEmpty = (flags & 0x10) != 0;
  final envDoubles = _envelopeDoubles[envelopeCode];
  if (envDoubles == null) throw WmpException('Invalid GeoPackage envelope code $envelopeCode');
  final data = ByteData.sublistView(blob);
  final srsId = data.getInt32(4, headerEndian);
  if (isEmpty) return empty;
  final reader = _WkbReader(data, 8 + envDoubles * 8);
  final geom = reader.read();
  return GpkgGeometry(geom.type, geom.coordinates, srsId: srsId, geometries: geom.geometries);
}

class _WkbReader {
  _WkbReader(this.data, this.offset);

  final ByteData data;
  int offset;
  late Endian endian;

  void _need(int bytes) {
    if (offset + bytes > data.lengthInBytes) throw WmpException('Truncated WKB geometry');
  }

  int _u32() {
    _need(4);
    final v = data.getUint32(offset, endian);
    offset += 4;
    return v;
  }

  double _f64() {
    _need(8);
    final v = data.getFloat64(offset, endian);
    offset += 8;
    return v;
  }

  GpkgGeometry read() {
    _need(1);
    endian = data.getUint8(offset) == 1 ? Endian.little : Endian.big;
    offset += 1;
    var code = _u32();
    var dims = 2;
    // EWKB flags
    if (code & 0x80000000 != 0) dims++;
    if (code & 0x40000000 != 0) dims++;
    code &= 0x0FFFFFFF;
    // ISO codes: 1000 = Z, 2000 = M, 3000 = ZM
    if (code >= 3000) {
      dims = 4;
      code -= 3000;
    } else if (code >= 2000) {
      dims = 3;
      code -= 2000;
    } else if (code >= 1000) {
      dims = 3;
      code -= 1000;
    }
    List<double> point() {
      final x = _f64(), y = _f64();
      for (var i = 2; i < dims; i++) {
        _f64();
      }
      return [x, y];
    }

    List<List<double>> points() {
      final n = _u32();
      _need(n * dims * 8);
      return [for (var i = 0; i < n; i++) point()];
    }

    List<List<List<double>>> rings() => [for (var i = 0, n = _u32(); i < n; i++) points()];

    List<T> parts<T>(T Function(GpkgGeometry) pick) {
      final n = _u32();
      return [for (var i = 0; i < n; i++) pick(read())];
    }

    switch (code) {
      case 1:
        final p = point();
        return (p[0].isNaN && p[1].isNaN) ? empty : GpkgGeometry('Point', p);
      case 2:
        return GpkgGeometry('LineString', points());
      case 3:
        return GpkgGeometry('Polygon', rings());
      case 4:
        return GpkgGeometry('MultiPoint', parts((g) => g.coordinates));
      case 5:
        return GpkgGeometry('MultiLineString', parts((g) => g.coordinates));
      case 6:
        return GpkgGeometry('MultiPolygon', parts((g) => g.coordinates));
      case 7:
        return GpkgGeometry('GeometryCollection', null, geometries: parts((g) => g));
      default:
        throw WmpException('Unsupported WKB geometry type $code');
    }
  }
}
