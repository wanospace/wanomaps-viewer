/// Ground elevation along a track: read from the global elevation model the hillshade uses
/// (AWS Terrain Tiles, Terrarium encoding; SRTM ~30 m in Indonesia), so a track has a height
/// profile even when the phone's GPS altitude is missing or noisy.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../intel/http_cache.dart' show kIntelUserAgent;
import 'geodesy.dart';

const kTerrariumUrl = 'https://s3.amazonaws.com/elevation-tiles-prod/terrarium';
const kDemZoom = 12; // ~38 m pixels at the equator, close to SRTM's own resolution

/// Height in metres from a Terrarium pixel.
double terrariumHeight(int r, int g, int b) => r * 256 + g + b / 256 - 32768;

/// One sample of a profile: distance from the start (m) and height (m), or null where unknown.
class ProfilePoint {
  const ProfilePoint(this.distance, this.ground, this.gps);
  final double distance;
  final double? ground, gps;
}

/// Climb statistics with a dead band, so small ups and downs (model noise, GPS jitter) are not
/// counted as climbing.
class Climb {
  Climb(Iterable<double?> heights, {double threshold = 3}) {
    double? ref;
    for (final h in heights) {
      if (h == null || !h.isFinite) continue;
      min = min == null ? h : math.min(min!, h);
      max = max == null ? h : math.max(max!, h);
      if (ref == null) {
        ref = h;
      } else if (h - ref >= threshold) {
        ascent += h - ref;
        ref = h;
      } else if (ref - h >= threshold) {
        descent += ref - h;
        ref = h;
      }
    }
  }
  double? min, max;
  double ascent = 0, descent = 0;
  bool get hasData => min != null;
}

/// Points every [step] metres along the lines (segments are joined end to start), keeping the GPS
/// altitude of the nearest recorded fix.
List<({double distance, double lon, double lat, double? gps})> resample(
    List<({double lon, double lat, double? alt})> pts, double step) {
  final out = <({double distance, double lon, double lat, double? gps})>[];
  if (pts.isEmpty) return out;
  out.add((distance: 0, lon: pts.first.lon, lat: pts.first.lat, gps: pts.first.alt));
  var along = 0.0, next = step;
  for (var i = 1; i < pts.length; i++) {
    final a = pts[i - 1], b = pts[i];
    final d = distance([a.lon, a.lat], [b.lon, b.lat]);
    while (d > 0 && next <= along + d) {
      final f = (next - along) / d;
      out.add((
        distance: next,
        lon: a.lon + (b.lon - a.lon) * f,
        lat: a.lat + (b.lat - a.lat) * f,
        gps: f < 0.5 ? a.alt : b.alt,
      ));
      next += step;
    }
    along += d;
  }
  final last = pts.last;
  if (out.last.distance < along - 1e-6) out.add((distance: along, lon: last.lon, lat: last.lat, gps: last.alt));
  return out;
}

/// Reads heights from Terrarium tiles, downloading each tile once (kept on disk in [cacheDir]).
class DemSampler {
  DemSampler(this.cacheDir);
  final String cacheDir;
  final _tiles = <String, img.Image?>{};
  static final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..userAgent = kIntelUserAgent;

  Future<img.Image?> _tile(int x, int y) async {
    final key = '$kDemZoom-$x-$y';
    if (_tiles.containsKey(key)) return _tiles[key];
    final f = File('$cacheDir${Platform.pathSeparator}dem-$key.png');
    Uint8List? bytes;
    if (f.existsSync()) bytes = f.readAsBytesSync();
    if (bytes == null) {
      final req = await _client.getUrl(Uri.parse('$kTerrariumUrl/$kDemZoom/$x/$y.png'));
      final res = await req.close().timeout(const Duration(seconds: 25));
      final b = BytesBuilder(copy: false);
      await for (final c in res) {
        b.add(c);
      }
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      bytes = b.takeBytes();
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(bytes);
    }
    return _tiles[key] = img.decodePng(bytes);
  }

  /// Height at a point (bilinear between pixel centres), or null where the model has no value.
  Future<double?> heightAt(double lon, double lat) async {
    final n = 1 << kDemZoom;
    final px = (lon + 180) / 360 * n * 256;
    final latR = lat * math.pi / 180;
    final py = (1 - math.log(math.tan(latR) + 1 / math.cos(latR)) / math.pi) / 2 * n * 256;
    final x0 = (px - 0.5).floor(), y0 = (py - 0.5).floor();
    final fx = px - 0.5 - x0, fy = py - 0.5 - y0;
    final v = <double?>[];
    for (final (dx, dy) in const [(0, 0), (1, 0), (0, 1), (1, 1)]) {
      final gx = x0 + dx, gy = y0 + dy;
      final t = await _tile((gx ~/ 256) % n, gy ~/ 256);
      if (t == null) return null;
      final p = t.getPixel(gx % 256, gy % 256);
      v.add(terrariumHeight(p.r.toInt(), p.g.toInt(), p.b.toInt()));
    }
    final top = v[0]! * (1 - fx) + v[1]! * fx, bottom = v[2]! * (1 - fx) + v[3]! * fx;
    return top * (1 - fy) + bottom * fy;
  }
}

/// The height profile of a track: about [samples] points, ground height from the model and the
/// recorded GPS altitude where the phone gave one.
Future<List<ProfilePoint>> trackProfile(List<({double lon, double lat, double? alt})> pts, DemSampler dem,
    {int samples = 250}) async {
  var total = 0.0;
  for (var i = 1; i < pts.length; i++) {
    total += distance([pts[i - 1].lon, pts[i - 1].lat], [pts[i].lon, pts[i].lat]);
  }
  final step = math.max(10.0, total / samples);
  final out = <ProfilePoint>[];
  for (final s in resample(pts, step)) {
    out.add(ProfilePoint(s.distance, await dem.heightAt(s.lon, s.lat), s.gps));
  }
  return out;
}
