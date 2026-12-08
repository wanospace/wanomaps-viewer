import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Hillshade of one Terrarium elevation tile (AWS Terrain Tiles: height = R*256 + G + B/256 − 32768 m),
/// tinted in the app's greens. Returns PNG bytes. [zFactor] exaggerates relief so low hills still read.
Uint8List shadeTerrarium(Uint8List png, {double zFactor = 4}) {
  final src = img.decodePng(png)!;
  final w = src.width, h = src.height;
  final e = Float64List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final p = src.getPixel(x, y);
      e[y * w + x] = p.r * 256 + p.g + p.b / 256 - 32768;
    }
  }
  final out = img.Image(width: w, height: h);
  const az = (360 - 315 + 90) * math.pi / 180, alt = 45 * math.pi / 180; // compass 315° (NW) as a math angle
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      double at(int dx, int dy) => e[(y + dy).clamp(0, h - 1) * w + (x + dx).clamp(0, w - 1)];
      final dzdx = (at(1, 0) - at(-1, 0)) / 2 * zFactor / 100, dzdy = (at(0, 1) - at(0, -1)) / 2 * zFactor / 100;
      final slope = math.atan(math.sqrt(dzdx * dzdx + dzdy * dzdy));
      final aspect = math.atan2(dzdy, -dzdx);
      final s = (math.sin(alt) * math.cos(slope) + math.cos(alt) * math.sin(slope) * math.cos(az - aspect)).clamp(0.0, 1.0);
      final sea = e[y * w + x] <= 0;
      // sea: pale blue; land: from forest green in shadow to ivory in light
      if (sea) {
        out.setPixelRgb(x, y, 205, 222, 228);
      } else {
        out.setPixelRgb(x, y, (23 + 220 * s).round(), (61 + 180 * s).round(), (43 + 189 * s).round());
      }
    }
  }
  return img.encodePng(out);
}

final _cache = <String, Future<Uint8List?>>{};

/// Downloads and shades a Terrarium tile once per app run (null when offline).
Future<Uint8List?> shadedTerrainTile(String url) => _cache.putIfAbsent(url, () async {
      try {
        final req = await HttpClient().getUrl(Uri.parse(url));
        req.headers.set('User-Agent', 'WanoMaps (mobile GIS app)');
        final res = await req.close();
        if (res.statusCode != 200) return null;
        final bytes = Uint8List.fromList(await res.expand((b) => b).toList());
        return await Isolate.run(() => shadeTerrarium(bytes)); // await so a decode error is caught below
      } catch (_) {
        _cache.remove(url); // try again next time
        return null;
      }
    });
