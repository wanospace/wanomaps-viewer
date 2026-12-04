/// NASA FIRMS active fire detections (MODIS C6.1, VIIRS 375 m from S-NPP, NOAA-20, NOAA-21).
///
/// Uses the public regional "active fire data" CSV files (Southeast Asia; 24 h / 48 h / 7 d). They need
/// no MAP_KEY, so no key ever ships in the app and no proxy is needed for this dataset. Files are
/// cached for 20 minutes; FIRMS NRT data usually appears within about 3 hours of the overpass.
///
/// A detection is a thermal anomaly in a satellite pixel (375 m VIIRS, 1 km MODIS) — not a confirmed
/// fire on the ground and not a fire perimeter.
library;

import '../dataset.dart';
import '../http_cache.dart';

const kFirmsBase = 'https://firms.modaps.eosdis.nasa.gov/data/active_fire';

/// Shown when some satellites' files did not arrive (see the layer details for which).
const kFirmsSomeMissing = 'Some satellites could not be downloaded; fires they saw are not shown.';

class FirmsSource {
  const FirmsSource(this.id, this.label, this.folder, this.prefix, this.sensor);
  final String id, label, folder, prefix, sensor;

  String url(TimeWindow w) => '$kFirmsBase/$folder/csv/${prefix}_SouthEast_Asia_${switch (w) {
        TimeWindow.h24 => '24h',
        TimeWindow.h48 => '48h',
        TimeWindow.d7 => '7d',
      }}.csv';

  static const all = [
    FirmsSource('j1', 'VIIRS NOAA-20', 'noaa-20-viirs-c2', 'J1_VIIRS_C2', 'VIIRS'),
    FirmsSource('j2', 'VIIRS NOAA-21', 'noaa-21-viirs-c2', 'J2_VIIRS_C2', 'VIIRS'),
    FirmsSource('npp', 'VIIRS S-NPP', 'suomi-npp-viirs-c2', 'SUOMI_VIIRS_C2', 'VIIRS'),
    FirmsSource('modis', 'MODIS Terra/Aqua', 'modis-c6.1', 'MODIS_C6_1', 'MODIS'),
  ];
}

const firmsDataset = DatasetDef(
  id: 'firms',
  name: 'Active fire detections (FIRMS)',
  category: DataCategory.fire,
  kind: DataKind.observation,
  type: DataType.points,
  description: 'Thermal hotspots detected by satellites (VIIRS on S-NPP, NOAA-20, NOAA-21 and MODIS on '
      'Terra/Aqua), near real time. Coloured by age; tap a point for satellite, time, confidence and fire '
      'radiative power.',
  provider: 'NASA FIRMS (LANCE / EOSDIS)',
  license: 'NASA open data — free use with attribution. "We acknowledge the use of data and imagery from '
      'NASA\'s Fire Information for Resource Management System (FIRMS)."',
  coverage: 'Global; app uses the Southeast Asia file, filtered to the chosen area',
  resolution: 'VIIRS 375 m pixel · MODIS 1 km pixel',
  period: 'Last 24 h, 48 h or 7 days (rolling)',
  updateFrequency: 'Several overpasses per day; NRT data usually within ~3 h of the overpass',
  limitations: [
    'A detection is a hot pixel, not a confirmed fire. Gas flares, hot industrial sites or sun-glint can '
        'also trigger it; small or short fires can be missed.',
    'Location is the pixel centre: the fire can be anywhere in a 375 m (VIIRS) or 1 km (MODIS) pixel, '
        'larger towards the edge of the swath.',
    'Clouds and thick smoke hide fires — no detection does not mean no fire.',
    'Time is the satellite overpass (UTC), shown also in WIB.',
  ],
  sourceUrl: 'https://firms.modaps.eosdis.nasa.gov/active_fire/',
  temporal: true,
);

/// Normalised detection confidence: VIIRS gives l/n/h, MODIS 0–100 (FIRMS guidance: < 30 low,
/// 30–79 nominal, ≥ 80 high).
String firmsConfidence(String raw) {
  final r = raw.trim().toLowerCase();
  if (r.startsWith('h')) return 'high';
  if (r.startsWith('n')) return 'nominal';
  if (r.startsWith('l')) return 'low';
  final v = int.tryParse(r);
  if (v == null) return 'unknown';
  return v >= 80 ? 'high' : (v >= 30 ? 'nominal' : 'low');
}

/// Parses one FIRMS CSV into GeoJSON point features inside [area]. Columns are read by name, so the
/// MODIS (brightness/bright_t31) and VIIRS (bright_ti4/bright_ti5) layouts both work.
List<Map<String, Object?>> parseFirmsCsv(String csv, FirmsSource src, AreaOfInterest area) {
  final lines = csv.split('\n');
  if (lines.isEmpty) return const [];
  final head = lines.first.trim().split(',');
  int col(String name) => head.indexOf(name);
  final iLat = col('latitude'), iLon = col('longitude'), iDate = col('acq_date'), iTime = col('acq_time');
  final iSat = col('satellite'), iConf = col('confidence'), iFrp = col('frp'), iDn = col('daynight');
  final iScan = col('scan'), iTrack = col('track');
  final iBt = col('bright_ti4') >= 0 ? col('bright_ti4') : col('brightness');
  if (iLat < 0 || iLon < 0 || iDate < 0 || iTime < 0) {
    throw ConnectorException('${src.label}: unexpected file format.');
  }
  final out = <Map<String, Object?>>[];
  for (var k = 1; k < lines.length; k++) {
    final line = lines[k].trim();
    if (line.isEmpty) continue;
    final c = line.split(',');
    if (c.length < head.length) continue;
    final lat = double.tryParse(c[iLat]), lon = double.tryParse(c[iLon]);
    if (lat == null || lon == null || !area.contains(lon, lat)) continue;
    final hhmm = c[iTime].padLeft(4, '0');
    final t = DateTime.tryParse('${c[iDate]}T${hhmm.substring(0, 2)}:${hhmm.substring(2)}:00Z');
    if (t == null) continue;
    double? num(int i) => i < 0 ? null : double.tryParse(c[i]);
    final confRaw = iConf < 0 ? '' : c[iConf];
    out.add({
      'type': 'Feature',
      'properties': {
        'src': src.label,
        'sensor': src.sensor,
        'sat': iSat < 0 ? '' : c[iSat],
        'ms': t.millisecondsSinceEpoch,
        'conf': firmsConfidence(confRaw),
        'conf_raw': confRaw,
        'frp': num(iFrp),
        'bt': num(iBt),
        'scan': num(iScan),
        'track': num(iTrack),
        'dn': iDn < 0 ? '' : c[iDn],
        // exact provider coordinates: geometry returned by a map tap is quantised to the tile grid
        'lon': lon,
        'lat': lat,
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [lon, lat],
      },
    });
  }
  return out;
}

class FirmsConnector implements Connector {
  FirmsConnector(this.cache, {this.sources = FirmsSource.all});
  final HttpCache cache;
  final List<FirmsSource> sources;

  @override
  DatasetDef get def => firmsDataset;

  @override
  Future<LayerResult> fetch({
    required AreaOfInterest area,
    required TimeWindow window,
    required bool Function() isCancelled,
    bool force = false,
    Map<String, String> options = const {},
  }) async {
    final features = <Map<String, Object?>>[];
    final notes = <String>[];
    DateTime? oldest;
    var anyOk = false, anyStale = false, allCached = true, bytes = 0;
    String? lastError;
    var offline = false;
    for (final s in sources) {
      if (isCancelled()) return LayerResult.idle;
      try {
        final body = await cache.get(s.url(window), maxAge: const Duration(minutes: 20), force: force,
            accept: (b) => b.trimLeft().startsWith('latitude,')); // both FIRMS layouts start so
        if (isCancelled()) return LayerResult.idle;
        final f = parseFirmsCsv(body.text, s, area);
        features.addAll(f);
        anyOk = true;
        bytes += body.bytes;
        allCached &= body.fromCache;
        anyStale |= body.stale;
        if (oldest == null || body.fetchedAt.isBefore(oldest)) oldest = body.fetchedAt;
        notes.add('${s.label}: ${f.length} in area${body.stale ? ' (offline — copy from ${_hhmm(body.fetchedAt)})' : ''}');
      } on ConnectorException catch (e) {
        lastError = e.message;
        offline |= e.offline;
        notes.add('${s.label}: ${e.message}');
      }
    }
    if (!anyOk) {
      throw ConnectorException(lastError ?? 'No data.', offline: offline);
    }
    // A satellite whose file did not arrive is missing data, not "no fire": never report zero then.
    final missing = lastError != null;
    if (missing && features.isEmpty) throw ConnectorException(kFirmsSomeMissing, offline: offline);
    // newest first: the map draws later features on top
    features.sort((a, b) => ((a['properties'] as Map)['ms'] as int).compareTo((b['properties'] as Map)['ms'] as int));
    return LayerResult(
      status: features.isEmpty ? FetchStatus.empty : FetchStatus.ok,
      features: features,
      fetchedAt: oldest,
      fromCache: allCached || anyStale,
      message: missing ? kFirmsSomeMissing : (anyStale ? 'Offline — showing the last downloaded data.' : ''),
      notes: notes,
      bytes: bytes,
    );
  }

  static String _hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}
