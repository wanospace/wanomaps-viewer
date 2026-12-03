/// Monthly rainfall from CHIRPS v3 (Climate Hazards Center, UC Santa Barbara): satellite infrared plus rain
/// gauges, 0.05° (~5 km), land only, 1981 to last month. Optional comparison with the long-term mean
/// (CHPclim v2, the climatology CHIRPS v3 is built on).
///
/// The files are global Cloud Optimized GeoTIFFs. The app reads only the part it needs with HTTP range
/// requests (Kalimantan: one 512 × 512 tile, a few hundred KB) and colours it on the phone. No key, no
/// proxy. Published months never change, so downloads are kept for a long time.
library;

import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../dataset.dart';
import '../http_cache.dart';
import '../tiff_lite.dart';

const kChirpsBase = 'https://data.chc.ucsb.edu/products/CHIRPS/v3.0/monthly/global/cogs';
const kChpClimBase = 'https://data.chc.ucsb.edu/products/CHPclim/v2/monthly_9090';
const kChirpsCell = 0.05;
const kChirpsMonthsBack = 24; // months offered in the picker

String _two(int v) => v.toString().padLeft(2, '0');
String chirpsUrl(int year, int month) => '$kChirpsBase/chirps-v3.0.$year.${_two(month)}.cog';
String chpClimUrl(int month) => '$kChpClimBase/CHPclim2.90-90.${_two(month)}.tif';

/// Area read for each area-of-interest choice: Kalimantan as it is; "whole region" means Indonesia here
/// (the file is global, but a phone does not need the continent).
(String, double, double, double, double) chirpsArea(AreaOfInterest a) => a.id == 'kalimantan'
    ? ('Kalimantan', a.west, a.south, a.east, a.north)
    : ('Indonesia', 94.0, -11.5, 142.0, 6.5);

/// The month to show: 'YYYY-MM' from the options, else null (= newest published).
(int, int)? chirpsMonthOption(Map<String, String> o) {
  final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(o['chirps.month'] ?? '');
  if (m == null) return null;
  final y = int.parse(m.group(1)!), mo = int.parse(m.group(2)!);
  return mo >= 1 && mo <= 12 ? (y, mo) : null;
}

bool chirpsPercent(Map<String, String> o) => o['chirps.mode'] == 'percent';

(int, int) monthBefore(int y, int m, [int n = 1]) {
  final t = y * 12 + (m - 1) - n;
  return (t ~/ 12, t % 12 + 1);
}

/// Colour classes. Totals in mm per month; comparison in percent of the long-term mean.
const kChirpsTotalLegend = <(double, String, int)>[
  (0, '0', 0xFF8C510A),
  (50, '50', 0xFFD8B365),
  (100, '100', 0xFFF6E8C3),
  (150, '150', 0xFFC7EAE5),
  (200, '200', 0xFF80CDC1),
  (300, '300', 0xFF35978F),
  (400, '400', 0xFF2166AC),
  (600, '600+', 0xFF053061),
];
const kChirpsPercentLegend = <(double, String, int)>[
  (0, '<25%', 0xFF8C2D04),
  (25, '25', 0xFFD95F0E),
  (50, '50', 0xFFFE9929),
  (75, '75', 0xFFFED98E),
  (90, '90–110', 0xFFF7F7F7),
  (110, '110', 0xFFA6DBA0),
  (125, '125', 0xFF5AAE61),
  (150, '150', 0xFF1B7837),
  (200, '>200%', 0xFF00441B),
];

int classColor(List<(double, String, int)> legend, double v) {
  var c = legend.first.$3;
  for (final (min, _, color) in legend) {
    if (v >= min) c = color;
  }
  return c;
}

const chirpsDataset = DatasetDef(
  id: 'chirps',
  name: 'Rainfall per month (CHIRPS)',
  category: DataCategory.rainfall,
  kind: DataKind.observation,
  type: DataType.raster,
  description: 'How much rain fell in a month, from satellites combined with rain gauges — or how that month '
      'compares with the long-term normal (drier or wetter than usual). Useful for dry-season and fire risk '
      'planning, planting and water management. Tap the map to read the value at a point.',
  provider: 'Climate Hazards Center, UC Santa Barbara (CHIRPS v3, CHPclim v2)',
  license: 'Free to use with citation of the Climate Hazards Center (CHIRPS)',
  coverage: 'Land 60° N – 60° S; the app reads Kalimantan or Indonesia',
  resolution: '0.05° (about 5.5 km)',
  period: 'Monthly, 1981 to the last finished month (the app offers the last 24 months)',
  updateFrequency: 'Final month published around the third week of the following month',
  limitations: [
    'One pixel is about 5.5 × 5.5 km — a regional picture, not one field.',
    'Where rain gauges are few (much of inland Kalimantan) the value rests mostly on satellites and can be off.',
    'Not current: the newest month appears around the third week of the next month.',
    'Land only: sea and lakes show no colour (no data, not zero rain).',
    'The "normal" is the long-term mean of CHPclim v2; percentages far from 100 in very dry months can come '
        'from small amounts.',
  ],
  sourceUrl: 'https://www.chc.ucsb.edu/data/chirps3',
);

/// Pixel window of an area in a global grid with origin (-180, [top]).
({int c0, int c1, int r0, int r1}) chirpsWindow(double west, double south, double east, double north, double top) => (
      c0: ((west + 180) / kChirpsCell).floor(),
      c1: ((east + 180) / kChirpsCell).ceil(),
      r0: ((top - north) / kChirpsCell).floor(),
      r1: ((top - south) / kChirpsCell).ceil(),
    );

class ChirpsConnector implements Connector {
  ChirpsConnector(this.cache);
  final HttpCache cache;

  static const _forever = Duration(days: 60);

  @override
  DatasetDef get def => chirpsDataset;

  @override
  Future<LayerResult> fetch({
    required AreaOfInterest area,
    required TimeWindow window,
    required bool Function() isCancelled,
    bool force = false,
    Map<String, String> options = const {},
  }) async {
    final (areaName, west, south, east, north) = chirpsArea(area);
    // month: the chosen one, else the newest published (try last month, then earlier)
    var ym = chirpsMonthOption(options);
    Uint8List? head;
    var notes = <String>[];
    if (ym == null) {
      final now = DateTime.now().toUtc();
      for (var back = 1; back <= 4 && head == null; back++) {
        final (y, m) = monthBefore(now.year, now.month, back);
        try {
          // a missing month is checked again after a day; a published one is kept
          head = await cache.getRange(chirpsUrl(y, m), 0, 65535, maxAge: const Duration(hours: 20), force: force);
          ym = (y, m);
        } on ConnectorException catch (e) {
          if (e.offline) rethrow;
        }
        if (isCancelled()) return LayerResult.idle;
      }
      if (head == null) throw ConnectorException('No recent CHIRPS month is published.');
    } else {
      try {
        head = await cache.getRange(chirpsUrl(ym.$1, ym.$2), 0, 65535, maxAge: _forever, force: force);
      } on ConnectorException catch (e) {
        if (e.offline) rethrow;
        throw ConnectorException('This month is not published by CHIRPS (yet).');
      }
    }
    final (year, month) = ym!;
    final url = chirpsUrl(year, month);

    // ---- the month's rainfall: tiles of the global COG (origin -180, 60; 0.05°)
    final ifd = readIfd(head, firstIfdOffset(head));
    final width = tiffInt(ifd, 256, head), height = tiffInt(ifd, 257, head);
    final tw = tiffInt(ifd, 322, head), th = tiffInt(ifd, 323, head);
    if (width != 7200 || height != 2400 || tiffInt(ifd, 259, head) != 5 || tiffInt(ifd, 258, head) != 32 ||
        tiffInt(ifd, 317, head, orElse: 1) != 1) {
      throw ConnectorException('CHIRPS file layout has changed; the app cannot read it yet.');
    }
    final offsets = tiffInts(ifd[324]!, head), counts = tiffInts(ifd[325]!, head);
    final w = chirpsWindow(west, south, east, north, 60);
    final gw = w.c1 - w.c0, gh = w.r1 - w.r0;
    final values = Float32List(gw * gh)..fillRange(0, gw * gh, double.nan);
    final tilesAcross = (width + tw - 1) ~/ tw;
    var bytes = head.length;
    for (var tr = w.r0 ~/ th; tr <= (w.r1 - 1) ~/ th; tr++) {
      for (var tc = w.c0 ~/ tw; tc <= (w.c1 - 1) ~/ tw; tc++) {
        final t = tr * tilesAcross + tc;
        final raw = await cache.getRange(url, offsets[t], offsets[t] + counts[t] - 1, maxAge: _forever, force: force);
        bytes += raw.length;
        if (isCancelled()) return LayerResult.idle;
        final tile = await Isolate.run(() => float32s(lzwDecode(raw, expectedLength: tw * th * 4)));
        for (var r = math.max(w.r0, tr * th); r < math.min(w.r1, (tr + 1) * th); r++) {
          for (var c = math.max(w.c0, tc * tw); c < math.min(w.c1, (tc + 1) * tw); c++) {
            final v = tile[(r - tr * th) * tw + (c - tc * tw)];
            values[(r - w.r0) * gw + (c - w.c0)] = v < 0 ? double.nan : v; // -9999 = no data
          }
        }
      }
    }

    // ---- long-term mean for the same calendar month (strips, origin -180, 90), only when asked for
    Float32List? normal;
    final percent = chirpsPercent(options);
    if (percent) {
      try {
        normal = await _normal(month, w.c0, w.c1, w.r0 + 600, w.r1 + 600, force: force, onBytes: (n) => bytes += n);
      } on ConnectorException catch (e) {
        if (e.offline) rethrow;
        notes = ['Long-term mean not available: ${e.message}'];
      }
      if (isCancelled()) return LayerResult.idle;
    }

    final grid = RasterGrid(
      west: -180 + w.c0 * kChirpsCell,
      north: 60 - w.r0 * kChirpsCell,
      cell: kChirpsCell,
      width: gw,
      height: gh,
      values: values,
      normal: normal,
    );
    if (!values.any((v) => !v.isNaN)) throw ConnectorException('CHIRPS has no data for $areaName in this month.');
    final png = await Isolate.run(() => chirpsPng(grid, percent: percent && normal != null));
    return LayerResult(
      status: FetchStatus.ok,
      image: png,
      grid: grid,
      validTime: DateTime.utc(year, month),
      fetchedAt: DateTime.now(),
      bytes: bytes,
      notes: notes,
      message: percent && normal == null ? 'shown as totals' : '',
    );
  }

  /// CHPclim v2 rows [r0, r1) and columns [c0, c1) for [month]. The file stores one LZW strip per row.
  Future<Float32List> _normal(int month, int c0, int c1, int r0, int r1,
      {required bool force, required void Function(int) onBytes}) async {
    final url = chpClimUrl(month);
    final head = await cache.getRange(url, 0, 15, maxAge: _forever, force: force);
    final at = firstIfdOffset(head);
    final dirBytes = await cache.getRange(url, at, at + 2 + 40 * 12 + 4, maxAge: _forever, force: force);
    final ifd = readIfd(dirBytes, at, base: at);
    final width = tiffInt(ifd, 256, dirBytes, base: at), height = tiffInt(ifd, 257, dirBytes, base: at);
    if (width != 7200 || height != 3600 || tiffInt(ifd, 259, dirBytes, base: at) != 5 ||
        tiffInt(ifd, 278, dirBytes, base: at) != 1) {
      throw ConnectorException('climatology file layout has changed');
    }
    final so = ifd[273]!, sb = ifd[279]!;
    Future<List<int>> part(TiffEntry e) async {
      final from = e.offset + r0 * 4, to = e.offset + r1 * 4 - 1;
      final b = await cache.getRange(url, from, to, maxAge: _forever, force: force);
      final d = ByteData.sublistView(b);
      return [for (var i = 0; i < r1 - r0; i++) d.getUint32(i * 4, Endian.little)];
    }

    final offs = await part(so), lens = await part(sb);
    final start = offs.first, end = offs.last + lens.last - 1;
    for (var i = 0; i + 1 < offs.length; i++) {
      if (offs[i + 1] != offs[i] + lens[i]) throw ConnectorException('climatology rows are not stored in order');
    }
    final block = await cache.getRange(url, start, end, maxAge: _forever, force: force);
    onBytes(block.length);
    return Isolate.run(() {
      final gw = c1 - c0;
      final out = Float32List(gw * (r1 - r0));
      for (var i = 0; i < offs.length; i++) {
        final row = float32s(lzwDecode(Uint8List.sublistView(block, offs[i] - start, offs[i] - start + lens[i]),
            expectedLength: width * 4));
        for (var c = c0; c < c1; c++) {
          final v = row[c];
          out[i * gw + (c - c0)] = v < 0 ? double.nan : v;
        }
      }
      return out;
    });
  }
}

/// Colours the grid: monthly totals, or percent of the long-term mean. No data stays transparent.
Uint8List chirpsPng(RasterGrid g, {required bool percent}) {
  final im = img.Image(width: g.width, height: g.height, numChannels: 4);
  final n = g.normal;
  for (var r = 0; r < g.height; r++) {
    for (var c = 0; c < g.width; c++) {
      final i = r * g.width + c;
      final v = g.values[i];
      double? x;
      if (!v.isNaN) {
        if (!percent) {
          x = v;
        } else if (n != null && !n[i].isNaN && n[i] > 0) {
          x = v / n[i] * 100;
        }
      }
      if (x == null) {
        im.setPixelRgba(c, r, 0, 0, 0, 0);
        continue;
      }
      final col = classColor(percent ? kChirpsPercentLegend : kChirpsTotalLegend, x);
      im.setPixelRgba(c, r, (col >> 16) & 0xFF, (col >> 8) & 0xFF, col & 0xFF, 255);
    }
  }
  return img.encodePng(im);
}
