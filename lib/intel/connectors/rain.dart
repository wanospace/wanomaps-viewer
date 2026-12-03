/// Rain now: NASA GPM IMERG precipitation rate (30-minute, Early run) as map tiles from NASA GIBS.
///
/// The app asks GIBS which half-hour is the newest one published (a ~400 byte "describe domains"
/// answer), then draws that exact half-hour, so the map always says which time it shows. No key.
///
/// IMERG is a satellite estimate (microwave + infrared, gauge-free in the Early run), about 10 km per
/// pixel, published roughly 4–6 hours after the observation. It is not a rain-gauge measurement.
library;

import '../dataset.dart';
import '../http_cache.dart';

const kGibsBase = 'https://gibs.earthdata.nasa.gov/wmts/epsg3857/best';
const kImergLayer = 'IMERG_Precipitation_Rate_30min';
const kImergMatrixSet = 'GoogleMapsCompatible_Level6';

/// Tiles exist up to zoom 6 (~10 km pixels); MapLibre enlarges them beyond that.
const kImergMaxZoom = 6;

String imergTiles(DateTime t) =>
    '$kGibsBase/$kImergLayer/default/${gibsTime(t)}/$kImergMatrixSet/{z}/{y}/{x}.png';

String gibsTime(DateTime t) {
  final u = t.toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${u.year}-${two(u.month)}-${two(u.day)}T${two(u.hour)}:${two(u.minute)}:00Z';
}

String _day(DateTime t) => gibsTime(t).substring(0, 10);

/// GIBS "describe domains" URL for the IMERG half-hours between [from] and [to] (dates, UTC).
String imergDomainsUrl(DateTime from, DateTime to) =>
    '$kGibsBase/1.0.0/$kImergLayer/default/$kImergMatrixSet/all/${_day(from)}--${_day(to)}.xml';

/// Newest time in a GIBS domains answer, e.g. `<Domain>2026-12-03/2026-12-03T09:30:00Z/PT30M</Domain>`
/// (several intervals may be listed, comma separated). Null when the answer has no time.
DateTime? latestDomainTime(String xml) {
  final m = RegExp(r'<Domain>([^<]*)</Domain>').firstMatch(xml);
  if (m == null) return null;
  DateTime? best;
  for (final interval in m.group(1)!.split(',')) {
    final parts = interval.trim().split('/');
    final end = parts.length >= 2 ? parts[1] : parts.first;
    final t = DateTime.tryParse(end.endsWith('Z') || end.length <= 10 ? end : '${end}Z');
    if (t == null) continue;
    final u = end.length <= 10 ? DateTime.utc(t.year, t.month, t.day) : t.toUtc();
    if (best == null || u.isAfter(best)) best = u;
  }
  return best;
}

/// Legend: rain rate in mm/h and the colour GIBS uses for it (GPM_Precipitation_Rate colormap).
const kRainLegend = <(String, int)>[
  ('0.1', 0xFF00764E),
  ('0.5', 0xFF4EC300),
  ('1', 0xFFC3E400),
  ('2', 0xFFFFB006),
  ('5', 0xFFFF4233),
  ('10', 0xFFE70000),
  ('20', 0xFF9C0000),
  ('40+', 0xFF520000),
];

const rainDataset = DatasetDef(
  id: 'rain',
  name: 'Rain now (satellite, NASA IMERG)',
  category: DataCategory.rainfall,
  kind: DataKind.observation,
  type: DataType.raster,
  description: 'Rain rate from satellites for the newest half-hour NASA has published, in millimetres per hour. '
      'Shows where it is raining over a wide area (rain bands, storms); the time shown is the half-hour '
      'the picture is for.',
  provider: 'NASA GPM IMERG Early run, via NASA GIBS',
  license: 'NASA open data — free use; credit NASA GPM / GIBS',
  coverage: 'Global (60° N – 60° S)',
  resolution: '~10 km pixel (0.1°)',
  period: 'Newest available half-hour',
  updateFrequency: 'Every 30 minutes; published about 4–6 hours after the observation',
  limitations: [
    'Satellite estimate, not a rain gauge: light rain and short local showers can be missed or misplaced.',
    'One pixel is about 10 × 10 km — not for a single block or field.',
    'Not live: the newest picture is usually 4–6 hours old. The time is always shown.',
    'No colour means no rain was estimated; where there is no data the map shows nothing either, so check the time.',
  ],
  sourceUrl: 'https://gpm.nasa.gov/data/imerg',
);

class RainConnector implements Connector {
  RainConnector(this.cache);
  final HttpCache cache;

  @override
  DatasetDef get def => rainDataset;

  @override
  Future<LayerResult> fetch({
    required AreaOfInterest area,
    required TimeWindow window,
    required bool Function() isCancelled,
    bool force = false,
    Map<String, String> options = const {},
  }) async {
    final now = DateTime.now().toUtc();
    final body = await cache.get(imergDomainsUrl(now.subtract(const Duration(days: 1)), now.add(const Duration(days: 1))),
        maxAge: const Duration(minutes: 10), force: force);
    final t = latestDomainTime(body.text);
    if (t == null) throw ConnectorException('NASA has not published a recent rain picture.');
    return LayerResult(
      status: FetchStatus.ok,
      tiles: imergTiles(t),
      validTime: t,
      fetchedAt: body.fetchedAt,
      fromCache: body.fromCache,
      message: body.stale ? 'offline copy' : '',
      bytes: body.bytes,
    );
  }
}
