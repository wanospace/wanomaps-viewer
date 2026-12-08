import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:wanomaps_viewer/map/hillshade_preview.dart';

img.Color terrarium(img.Image i, double metres) {
  final v = metres + 32768;
  return i.getColor(v ~/ 256, (v % 256).floor(), 0);
}

void main() {
  test('Terrarium hillshade: sea stays blue, a NW-facing slope is lit, a SE-facing slope is shaded', () {
    final src = img.Image(width: 8, height: 4);
    for (var y = 0; y < 4; y++) {
      for (var x = 0; x < 8; x++) {
        // columns 0-1 sea, then a ridge peaking at x=4
        final h = x < 2 ? -5.0 : 200.0 - (x - 4).abs() * 80;
        src.setPixel(x, y, terrarium(src, h));
      }
    }
    final out = img.decodePng(shadeTerrarium(img.encodePng(src)))!;
    expect(out.getPixel(0, 1).b, 228, reason: 'sea');
    final west = out.getPixel(3, 1).r, east = out.getPixel(5, 1).r;
    expect(west, greaterThan(east), reason: 'light from the north-west');
  });
}
