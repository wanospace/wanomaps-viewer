/// Intelligence catalogue model. Pure Dart (no Flutter), so connectors and tests run anywhere.
///
/// Every dataset carries its provenance (provider, licence, coverage, resolution, period, update
/// frequency, limitations) and its **kind**: an observation is not a forecast, a forecast is not a
/// modelled risk. The UI shows the kind next to every value.
library;

import 'dart:typed_data';

enum DataCategory {
  fire('Fire & Haze'),
  rainfall('Rainfall & Climate'),
  flood('Flood & Water'),
  geology('Geology & Groundwater'),
  permits('Permits & Forest Policy'),
  vegetation('Land Cover & Vegetation'),
  imagery('Satellite Imagery'),
  drought('Drought & Soil Moisture'),
  terrain('Terrain & Peatland'),
  weather('Weather & Atmosphere'),
  plantation('Plantation Assets'),
  admin('Administrative Boundaries'),
  company('Custom Company Layers');

  const DataCategory(this.label);
  final String label;
}

/// What a value is. Shown on every layer and inspection sheet.
enum DataKind {
  observation('Observation', 'Detected or measured by a sensor'),
  forecast('Forecast', 'Predicted; actual local conditions may differ'),
  historical('Historical', 'Archive / climatology'),
  model('Modelled', 'Derived risk or susceptibility — not an observed event'),
  reference('Reference', 'Base map or reference data');

  const DataKind(this.label, this.meaning);
  final String label, meaning;
}

enum DataType { points, lines, polygons, raster, tiles }

/// Time window shared by all temporal layers.
enum TimeWindow {
  h24('24 h', Duration(hours: 24)),
  h48('48 h', Duration(hours: 48)),
  d7('7 days', Duration(days: 7));

  const TimeWindow(this.label, this.duration);
  final String label;
  final Duration duration;
}

/// Area of interest. Kalimantan first (project focus); the whole provider region on request.
class AreaOfInterest {
  const AreaOfInterest(this.id, this.name, this.west, this.south, this.east, this.north);
  final String id, name;
  final double west, south, east, north;

  bool contains(double lon, double lat) => lon >= west && lon <= east && lat >= south && lat <= north;

  /// Kalimantan incl. North Kalimantan and Sabah/Sarawak margins (Borneo island).
  static const kalimantan = AreaOfInterest('kalimantan', 'Kalimantan (Borneo)', 108.0, -4.6, 119.6, 7.5);
  static const seAsia = AreaOfInterest('seasia', 'Southeast Asia (whole file)', 60, -60, 180, 60);
  static const all = [kalimantan, seAsia];

  static AreaOfInterest byId(String? id) => all.firstWhere((a) => a.id == id, orElse: () => kalimantan);
}

class DatasetDef {
  const DatasetDef({
    required this.id,
    required this.name,
    required this.category,
    required this.kind,
    required this.type,
    required this.description,
    required this.provider,
    required this.license,
    required this.coverage,
    required this.resolution,
    required this.period,
    required this.updateFrequency,
    required this.limitations,
    this.sourceUrl = '',
    this.online = true,
    this.temporal = false,
  });

  final String id, name, description, provider, license, coverage, resolution, period, updateFrequency, sourceUrl;
  final DataCategory category;
  final DataKind kind;
  final DataType type;
  final List<String> limitations;
  final bool online; // needs internet to refresh (cached results stay viewable)
  final bool temporal; // follows the shared time window
}

/// Outcome of a fetch. "Empty" (provider answered, nothing in the area) and "no data" (could not
/// get an answer) are different states and are never shown alike.
enum FetchStatus { idle, loading, ok, empty, error }

class LayerResult {
  const LayerResult({
    required this.status,
    this.features = const [],
    this.fetchedAt,
    this.fromCache = false,
    this.message = '',
    this.notes = const [],
    this.bytes = 0,
    this.tiles,
    this.validTime,
    this.image,
    this.grid,
  });

  final FetchStatus status;
  final List<Map<String, Object?>> features; // GeoJSON features (WGS 84)
  final DateTime? fetchedAt; // when the provider data was downloaded
  final bool fromCache;
  final String message; // user-facing reason for error
  final List<String> notes; // per-source remarks ("NOAA-21: no file"), shown in details
  final int bytes;
  final String? tiles; // raster layers: tile URL template to draw, several joined by newlines (null = nothing to draw)
  final DateTime? validTime; // raster layers: the time (or year start) the picture shows, UTC
  final Uint8List? image; // raster layers drawn from one picture (PNG) covering [grid]'s extent
  final RasterGrid? grid; // values behind [image], for reading the value at a tapped point

  int get count => features.length;

  /// Something is on the map. A failed server keeps its tile URL for the next try, but drew nothing.
  bool get drawn => status != FetchStatus.error && (tiles != null || image != null || features.isNotEmpty);

  static const idle = LayerResult(status: FetchStatus.idle);
}

/// A north-up grid of values in WGS 84 degrees. NaN = no data.
class RasterGrid {
  const RasterGrid({
    required this.west,
    required this.north,
    required this.cell,
    required this.width,
    required this.height,
    required this.values,
    this.normal,
  });
  final double west, north, cell;
  final int width, height;
  final Float32List values;
  final Float32List? normal; // long-term mean for the same period, when known

  double get east => west + width * cell;
  double get south => north - height * cell;

  int? _index(double lon, double lat) {
    final c = ((lon - west) / cell).floor(), r = ((north - lat) / cell).floor();
    if (c < 0 || r < 0 || c >= width || r >= height) return null;
    return r * width + c;
  }

  /// Value at a point; null outside the grid or where there is no data.
  double? valueAt(double lon, double lat) {
    final i = _index(lon, lat);
    if (i == null) return null;
    final v = values[i];
    return v.isNaN ? null : v;
  }

  double? normalAt(double lon, double lat) {
    final i = _index(lon, lat);
    final n = normal;
    if (i == null || n == null) return null;
    final v = n[i];
    return v.isNaN ? null : v;
  }
}

/// Thrown by connectors with a user-facing message.
class ConnectorException implements Exception {
  ConnectorException(this.message, {this.offline = false});
  final String message;
  final bool offline;
  @override
  String toString() => message;
}

/// A data provider. One connector per dataset; it may combine several provider files.
abstract class Connector {
  DatasetDef get def;

  /// Fetch the layer for [area] and [window]. Must respect [isCancelled] between requests so
  /// obsolete requests stop early (a newer refresh supersedes them).
  Future<LayerResult> fetch({
    required AreaOfInterest area,
    required TimeWindow window,
    required bool Function() isCancelled,
    bool force = false,
    Map<String, String> options = const {},
  });
}
