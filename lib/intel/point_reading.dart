/// Reading raster map layers at one point: the land cover class and the satellite rain rate under the
/// finger, read from the same map tile the app draws (no extra service, nothing but the tile request).
///
/// Colours are matched exactly against the provider's own colour table, so a reading is the
/// provider's class or value range, never a guess. A transparent "no data" pixel stays no data.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'connectors/landcover.dart';
import 'connectors/rain.dart';
import 'connectors/water.dart';
import 'http_cache.dart' show kIntelUserAgent;

/// Tile column/row and the pixel inside a 256 px tile for [lon], [lat] at zoom [z] (Web Mercator).
({int x, int y, int px, int py}) tilePixel(double lon, double lat, int z) {
  final n = 1 << z;
  final latR = lat.clamp(-85.05112878, 85.05112878) * math.pi / 180;
  final wx = (lon + 180) / 360 * n;
  final wy = (1 - math.log(math.tan(latR) + 1 / math.cos(latR)) / math.pi) / 2 * n;
  final x = wx.floor().clamp(0, n - 1), y = wy.floor().clamp(0, n - 1);
  return (x: x, y: y, px: ((wx - x) * 256).floor().clamp(0, 255), py: ((wy - y) * 256).floor().clamp(0, 255));
}

/// EPSG:3857 bounding box "minx,miny,maxx,maxy" of tile [x], [y] at zoom [z].
String tileBbox3857(int z, int x, int y) {
  const o = math.pi * 6378137;
  final s = 2 * o / (1 << z);
  return '${x * s - o},${o - (y + 1) * s},${(x + 1) * s - o},${o - y * s}';
}

/// One reading: a label for the class/value, or none with the reason.
class PointReading {
  const PointReading.value(this.label, {this.color, this.value}) : noData = false;
  const PointReading.none(this.label, {this.noData = true})
      : color = null,
        value = null;
  final String label;
  final int? color; // ARGB of the class
  final double? value; // lower end of the value range, where the layer has numbers
  final bool noData; // true: the provider has no value here (never read as zero)
}

// ------------------------------------------------------------------ land cover

/// Land cover class for an opaque pixel colour (exact match to the service's cartographic colours).
PointReading landCoverFromPixel(int r, int g, int b, int a) {
  if (a < 128) return const PointReading.none('No data here (outside the map or masked)');
  final rgb = (r << 16) | (g << 8) | b;
  for (final (name, c) in kLandCoverLegend) {
    if ((c & 0xFFFFFF) == rgb) return PointReading.value(name, color: c);
  }
  if (rgb == 0xF2F2F2 || rgb == 0xFFFFFF) return const PointReading.value('Snow / ice', color: 0xFFF2F2F2);
  return const PointReading.none('Unknown class colour');
}

// ------------------------------------------------------------------ rain (IMERG)

/// Rain rate for a pixel colour of the GIBS IMERG tiles, from GIBS' own colour table
/// (GPM_Precipitation_Rate v1.3): each colour is one range of mm/h.
PointReading rainFromPixel(int r, int g, int b, int a) {
  final rgb = (r << 16) | (g << 8) | b;
  if (a < 128) {
    // GIBS paints "below 0.1 mm/h" light grey and "no data" mid grey, both transparent
    if (rgb == 0xBFBFBF) return const PointReading.none('No rain estimated (below 0.1 mm/h)', noData: false);
    return const PointReading.none('No data here for this half-hour');
  }
  for (final (c, lo, hi) in kGpmRateColors) {
    if (c == rgb) {
      String f(double v) => v >= 10 ? v.toStringAsFixed(0) : v.toStringAsFixed(v < 1 ? 2 : 1);
      final label = hi.isInfinite ? 'more than ${f(lo)} mm/h' : '${f(lo)}–${f(hi)} mm/h';
      return PointReading.value(label, color: 0xFF000000 | c, value: lo);
    }
  }
  return const PointReading.none('Unknown rain colour');
}

/// Rain-rate words for a value, as on the legend.
String rainWords(double mmPerHour) => switch (mmPerHour) {
      < 1 => 'Light rain',
      < 5 => 'Moderate rain',
      < 20 => 'Heavy rain',
      _ => 'Very heavy rain',
    };

// ------------------------------------------------------------------ flood & water

/// GSW occurrence tiles: a straight red→blue ramp, blue = share of clear views with water
/// (r + b = 255, g = 0). Classes as in [waterLayers]' legend.
PointReading occurrenceFromPixel(int r, int g, int b, int a) {
  final w = waterLayer('gsw-occurrence')!;
  if (a == 0) return PointReading.none(w.empty);
  if (g != 0 || (r + b - 255).abs() > 1) return const PointReading.none('Unknown class colour');
  final pct = (b * 100 / 255).round();
  final i = pct >= 100 ? 4 : (pct >= 75 ? 3 : pct ~/ 25);
  final (name, c) = w.legend[i];
  return PointReading.value(name, color: c, value: pct.toDouble());
}

/// GSW seasonality colours, 1 → 12 months (the provider's ramp from 99D9EA to 0000AA in 12 steps).
const kSeasonalityColors = [
  0x8CC6E4, 0x7FB4DF, 0x72A2DA, 0x6690D4, 0x597ECF, 0x4C6CCA, //
  0x3F5AC4, 0x3348BF, 0x2636BA, 0x1924B4, 0x0C12AF, 0x0000AA,
];

PointReading seasonalityFromPixel(int r, int g, int b, int a) {
  final w = waterLayer('gsw-seasonality')!;
  if (a == 0) return PointReading.none(w.empty);
  final m = kSeasonalityColors.indexOf((r << 16) | (g << 8) | b) + 1;
  if (m == 0) return const PointReading.none('Unknown class colour');
  final i = m <= 3 ? 0 : (m <= 6 ? 1 : (m <= 9 ? 2 : (m <= 11 ? 3 : 4)));
  final (name, c) = w.legend[i];
  return PointReading.value(name, color: c, value: m.toDouble());
}

/// GloFAS 100-year flood hazard: exact match to the service's legend colours.
PointReading floodHazardFromPixel(int r, int g, int b, int a) {
  final w = waterLayer('flood-hazard-100y')!;
  if (a < 128) return PointReading.none(w.empty);
  final rgb = (r << 16) | (g << 8) | b;
  for (final (name, c) in w.legend) {
    if ((c & 0xFFFFFF) == rgb) return PointReading.value(name, color: c);
  }
  return const PointReading.none('Unknown class colour');
}

/// What a water layer says at a point. GSW is read at its finest zoom (exact colours, no blending);
/// a missing GSW tile (outside its coverage) is no data, not dry land.
Future<PointReading> waterAt(WaterLayer w, double lon, double lat, double mapZoom) async {
  final gsw = w.tiles.contains('{z}');
  final z = gsw ? w.maxZoom : (mapZoom.floor() + 1).clamp(3, w.maxZoom);
  final t = tilePixel(lon, lat, z);
  final url = w.tiles
      .replaceFirst('{z}/{x}/{y}', '$z/${t.x}/${t.y}')
      .replaceFirst('{bbox-epsg-3857}', tileBbox3857(z, t.x, t.y));
  final (int, int, int, int) px;
  try {
    px = await _pixel(url, t.px, t.py);
  } on HttpException catch (e) {
    if (gsw && e.message == 'HTTP 404') return const PointReading.none('No data here (outside the map or masked)');
    rethrow;
  }
  final (r, g, b, a) = px;
  return switch (w.id) {
    'gsw-occurrence' => occurrenceFromPixel(r, g, b, a),
    'gsw-seasonality' => seasonalityFromPixel(r, g, b, a),
    _ => floodHazardFromPixel(r, g, b, a),
  };
}

// ------------------------------------------------------------------ fetching

final _client = HttpClient()
  ..connectionTimeout = const Duration(seconds: 12)
  ..userAgent = kIntelUserAgent;
final _tileMemo = <String, img.Image>{}; // a few tiles, so repeated taps do not download again

Future<img.Image> _tile(String url) async {
  final hit = _tileMemo[url];
  if (hit != null) return hit;
  final req = await _client.getUrl(Uri.parse(url));
  final res = await req.close().timeout(const Duration(seconds: 20));
  if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
  final b = BytesBuilder(copy: false);
  await for (final chunk in res) {
    b.add(chunk);
  }
  final im = img.decodePng(b.takeBytes());
  if (im == null) throw const FormatException('not a PNG tile');
  if (_tileMemo.length > 12) _tileMemo.remove(_tileMemo.keys.first);
  return _tileMemo[url] = im;
}

Future<(int, int, int, int)> _pixel(String url, int px, int py) async {
  final im = await _tile(url);
  final p = im.getPixel(px, py);
  // palette images keep the palette colour of transparent entries, which tells the reason apart
  return (p.r.toInt(), p.g.toInt(), p.b.toInt(), p.a.toInt());
}

/// Land cover class of [year] at a point, read at a zoom close to what is on screen.
Future<PointReading> landCoverAt(double lon, double lat, int year, double mapZoom) async {
  final z = (mapZoom.floor() + 1).clamp(3, kLandCoverMaxZoom);
  final t = tilePixel(lon, lat, z);
  final url = landCoverTiles(year).replaceFirst('{bbox-epsg-3857}', tileBbox3857(z, t.x, t.y));
  final (r, g, b, a) = await _pixel(url, t.px, t.py);
  return landCoverFromPixel(r, g, b, a);
}

/// IMERG rain rate at a point from the tiles of the shown half-hour ([tiles] template).
Future<PointReading> rainAt(double lon, double lat, String tiles) async {
  final t = tilePixel(lon, lat, kImergMaxZoom);
  final url = tiles.replaceFirst('{z}', '$kImergMaxZoom').replaceFirst('{x}', '${t.x}').replaceFirst('{y}', '${t.y}');
  final (r, g, b, a) = await _pixel(url, t.px, t.py);
  return rainFromPixel(r, g, b, a);
}

/// GIBS GPM_Precipitation_Rate colour table: (RGB, from mm/h, to mm/h).
const kGpmRateColors = <(int, double, double)>[
  (0x00764E, 0.1, 0.1059),
  (0x00784B, 0.1059, 0.1122),
  (0x007B48, 0.1122, 0.1189),
  (0x007E45, 0.1189, 0.1259),
  (0x008142, 0.1259, 0.1334),
  (0x00833E, 0.1334, 0.1413),
  (0x00863A, 0.1413, 0.1496),
  (0x008936, 0.1496, 0.1585),
  (0x008C32, 0.1585, 0.1679),
  (0x008E2E, 0.1679, 0.1778),
  (0x009129, 0.1778, 0.1884),
  (0x009424, 0.1884, 0.1995),
  (0x00971F, 0.1995, 0.2113),
  (0x00991A, 0.2113, 0.2239),
  (0x009C14, 0.2239, 0.2371),
  (0x009F0F, 0.2371, 0.2512),
  (0x00A209, 0.2512, 0.2661),
  (0x00A503, 0.2661, 0.2818),
  (0x03A700, 0.2818, 0.2985),
  (0x09AA00, 0.2985, 0.3162),
  (0x10AD00, 0.3162, 0.335),
  (0x17B000, 0.335, 0.3548),
  (0x1EB200, 0.3548, 0.3758),
  (0x26B500, 0.3758, 0.3981),
  (0x2DB800, 0.3981, 0.4217),
  (0x35BB00, 0.4217, 0.4467),
  (0x3DBD00, 0.4467, 0.4732),
  (0x45C000, 0.4732, 0.5012),
  (0x4EC300, 0.5012, 0.5309),
  (0x56C600, 0.5309, 0.5623),
  (0x5FC800, 0.5623, 0.5957),
  (0x68CB00, 0.5957, 0.631),
  (0x72CE00, 0.631, 0.6683),
  (0x7BD100, 0.6683, 0.7079),
  (0x85D400, 0.7079, 0.7499),
  (0x8FD600, 0.7499, 0.7943),
  (0x99D900, 0.7943, 0.8414),
  (0xA3DC00, 0.8414, 0.8913),
  (0xAEDF00, 0.8913, 0.9441),
  (0xB8E100, 0.9441, 1),
  (0xC3E400, 1, 1.0593),
  (0xCFE700, 1.0593, 1.122),
  (0xDAEA00, 1.122, 1.1885),
  (0xE6EC00, 1.1885, 1.2589),
  (0xEFED00, 1.2589, 1.3335),
  (0xF2E600, 1.3335, 1.4125),
  (0xF5E000, 1.4125, 1.4962),
  (0xF7D900, 1.4962, 1.5849),
  (0xFAD200, 1.5849, 1.6788),
  (0xFDCA00, 1.6788, 1.7783),
  (0xFFC201, 1.7783, 1.8836),
  (0xFFB904, 1.8836, 1.9953),
  (0xFFB006, 1.9953, 2.1135),
  (0xFFA809, 2.1135, 2.2387),
  (0xFFA00C, 2.2387, 2.3714),
  (0xFF980F, 2.3714, 2.5119),
  (0xFF9011, 2.5119, 2.6607),
  (0xFF8814, 2.6607, 2.8184),
  (0xFF8117, 2.8184, 2.9854),
  (0xFF7A1A, 2.9854, 3.1623),
  (0xFF731C, 3.1623, 3.3497),
  (0xFF6C1F, 3.3497, 3.5481),
  (0xFF6522, 3.5481, 3.7584),
  (0xFF5F25, 3.7584, 3.9811),
  (0xFF5927, 3.9811, 4.217),
  (0xFF532A, 4.217, 4.4668),
  (0xFF4D2D, 4.4668, 4.7315),
  (0xFF4730, 4.7315, 5.0119),
  (0xFF4233, 5.0119, 5.3088),
  (0xFF342C, 5.3088, 5.6234),
  (0xFF2626, 5.6234, 5.9566),
  (0xFF2020, 5.9566, 6.3096),
  (0xFF1A1A, 6.3096, 6.6834),
  (0xFF1313, 6.6834, 7.0795),
  (0xFF0D0D, 7.0795, 7.4989),
  (0xFF0707, 7.4989, 7.9433),
  (0xFF0101, 7.9433, 8.414),
  (0xFA0000, 8.414, 8.9125),
  (0xF30000, 8.9125, 9.4406),
  (0xED0000, 9.4406, 10),
  (0xE70000, 10, 10.5925),
  (0xE10000, 10.5925, 11.2202),
  (0xDA0000, 11.2202, 11.885),
  (0xD40000, 11.885, 12.5893),
  (0xCE0000, 12.5893, 13.3352),
  (0xC80000, 13.3352, 14.1254),
  (0xC20000, 14.1254, 14.9624),
  (0xBB0000, 14.9624, 15.8489),
  (0xB50000, 15.8489, 16.788),
  (0xAF0000, 16.788, 17.7828),
  (0xA90000, 17.7828, 18.8365),
  (0xA20000, 18.8365, 19.9526),
  (0x9C0000, 19.9526, 21.1349),
  (0x960000, 21.1349, 22.3872),
  (0x900000, 22.3872, 23.7137),
  (0x8A0000, 23.7137, 25.1189),
  (0x830000, 25.1189, 26.6072),
  (0x7D0000, 26.6072, 28.1838),
  (0x770000, 28.1838, 29.8538),
  (0x710000, 29.8538, 31.6228),
  (0x6A0000, 31.6228, 33.4966),
  (0x640000, 33.4966, 35.4813),
  (0x5E0000, 35.4813, 37.5837),
  (0x580000, 37.5837, 39.8107),
  (0x520000, 39.8107, 42.1697),
  (0x4B0000, 42.1697, 44.6684),
  (0x450000, 44.6684, 47.3151),
  (0x3F0000, 47.3151, 50.1187),
  (0x390000, 50.1187, 53.0884),
  (0x330000, 53.0884, double.infinity),
  (0xB1FAEE, 0.1, 0.1059),
  (0xAEFAEF, 0.1059, 0.1122),
  (0xAAF9EF, 0.1122, 0.1189),
  (0xA7F8F0, 0.1189, 0.1259),
  (0xA4F8F1, 0.1259, 0.1334),
  (0xA1F7F2, 0.1334, 0.1413),
  (0x9EF6F3, 0.1413, 0.1496),
  (0x9BF5F4, 0.1496, 0.1585),
  (0x98F4F4, 0.1585, 0.1679),
  (0x95F1F3, 0.1679, 0.1778),
  (0x92EEF2, 0.1778, 0.1884),
  (0x8FEBF1, 0.1884, 0.1995),
  (0x8CE7F0, 0.1995, 0.2113),
  (0x89E4EF, 0.2113, 0.2239),
  (0x86E0EE, 0.2239, 0.2371),
  (0x84DDED, 0.2371, 0.2512),
  (0x81D9EC, 0.2512, 0.2661),
  (0x7ED5EA, 0.2661, 0.2818),
  (0x7CD1E9, 0.2818, 0.2985),
  (0x79CDE8, 0.2985, 0.3162),
  (0x76C9E6, 0.3162, 0.335),
  (0x74C5E5, 0.335, 0.3548),
  (0x71C1E4, 0.3548, 0.3758),
  (0x6FBDE2, 0.3758, 0.3981),
  (0x6DB8E1, 0.3981, 0.4217),
  (0x6AB4DF, 0.4217, 0.4467),
  (0x68B0DD, 0.4467, 0.4732),
  (0x66ABDC, 0.4732, 0.5012),
  (0x63A7DA, 0.5012, 0.5309),
  (0x61A2D8, 0.5309, 0.5623),
  (0x5F9ED7, 0.5623, 0.5957),
  (0x5D99D5, 0.5957, 0.631),
  (0x5B95D3, 0.631, 0.6683),
  (0x5990D1, 0.6683, 0.7079),
  (0x578CCF, 0.7079, 0.7499),
  (0x5587CD, 0.7499, 0.7943),
  (0x5383CB, 0.7943, 0.8414),
  (0x517EC9, 0.8414, 0.8913),
  (0x4F7AC7, 0.8913, 0.9441),
  (0x4D75C5, 0.9441, 1),
  (0x4F73C4, 1, 1.0593),
  (0x4D70C5, 1.0593, 1.122),
  (0x4C6DC6, 1.122, 1.1885),
  (0x4B6AC7, 1.1885, 1.2589),
  (0x4A66C9, 1.2589, 1.3335),
  (0x4963CA, 1.3335, 1.4125),
  (0x485FCB, 1.4125, 1.4962),
  (0x465CCC, 1.4962, 1.5849),
  (0x4558CD, 1.5849, 1.6788),
  (0x4454CE, 1.6788, 1.7783),
  (0x4350D0, 1.7783, 1.8836),
  (0x424CD1, 1.8836, 1.9953),
  (0x4048D2, 1.9953, 2.1135),
  (0x3F44D3, 2.1135, 2.2387),
  (0x3E40D4, 2.2387, 2.3714),
  (0x3F3DD5, 2.3714, 2.5119),
  (0x413CD7, 2.5119, 2.6607),
  (0x433BD8, 2.6607, 2.8184),
  (0x4539D9, 2.8184, 2.9854),
  (0x4838DA, 2.9854, 3.1623),
  (0x4A37DB, 3.1623, 3.3497),
  (0x4D36DC, 3.3497, 3.5481),
  (0x5035DE, 3.5481, 3.7584),
  (0x5334DF, 3.7584, 3.9811),
  (0x5632E0, 3.9811, 4.217),
  (0x5931E1, 4.217, 4.4668),
  (0x5C30E2, 4.4668, 4.7315),
  (0x5F2FE4, 4.7315, 5.0119),
  (0x632EE5, 5.0119, 5.3088),
  (0x662DE6, 5.3088, 5.6234),
  (0x6A2BE7, 5.6234, 5.9566),
  (0x6A25E8, 5.9566, 6.3096),
  (0x6A1FE8, 6.3096, 6.6834),
  (0x6B19E9, 6.6834, 7.0795),
  (0x6D14E9, 7.0795, 7.4989),
  (0x6F12E5, 7.4989, 7.9433),
  (0x7010E1, 7.9433, 8.414),
  (0x720FDD, 8.414, 8.9125),
  (0x740DD9, 8.9125, 9.4406),
  (0x750CD5, 9.4406, 10),
  (0x770BD1, 10, 10.5925),
  (0x780ACC, 10.5925, 11.2202),
  (0x790AC7, 11.2202, 11.885),
  (0x7A0AC1, 11.885, 12.5893),
  (0x7A09BC, 12.5893, 13.3352),
  (0x7B09B7, 13.3352, 14.1254),
  (0x7B09B2, 14.1254, 14.9624),
  (0x7B09AC, 14.9624, 15.8489),
  (0x7A08A7, 15.8489, 16.788),
  (0x7A08A2, 16.788, 17.7828),
  (0x79089D, 17.7828, 18.8365),
  (0x780898, 18.8365, 19.9526),
  (0x770792, 19.9526, 21.1349),
  (0x76078D, 21.1349, 22.3872),
  (0x740788, 22.3872, 23.7137),
  (0x720683, 23.7137, 25.1189),
  (0x70067D, 25.1189, 26.6072),
  (0x6E0678, 26.6072, 28.1838),
  (0x6C0673, 28.1838, 29.8538),
  (0x69056E, 29.8538, 31.6228),
  (0x660569, 31.6228, 33.4966),
  (0x630563, 33.4966, 35.4813),
  (0x5E045D, 35.4813, 37.5837),
  (0x590456, 37.5837, 39.8107),
  (0x54044F, 39.8107, 42.1697),
  (0x4F0448, 42.1697, 44.6684),
  (0x490342, 44.6684, 47.3151),
  (0x44033C, 47.3151, 50.1187),
  (0x3F0336, 50.1187, 53.0884),
  (0x3A0330, 53.0884, double.infinity),
];
