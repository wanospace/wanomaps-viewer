import 'package:test/test.dart';
import 'package:wanomaps_viewer/intel/point_reading.dart';

void main() {
  test('tile and pixel of a point', () {
    final t = tilePixel(0, 0, 1);
    expect((t.x, t.y, t.px, t.py), (1, 1, 0, 0));
    final k = tilePixel(117.005, 0.756, 12);
    expect(k.x, 3379);
    expect(k.y, 2039);
    expect(tileBbox3857(0, 0, 0).split(',').map(double.parse).first, closeTo(-20037508.34, 0.01));
  });

  test('land cover colours are the provider classes; transparent is no data', () {
    expect(landCoverFromPixel(53, 130, 33, 255).label, 'Trees');
    expect(landCoverFromPixel(239, 207, 168, 255).label, 'Rangeland');
    expect(landCoverFromPixel(0, 0, 0, 0).noData, isTrue);
    expect(landCoverFromPixel(1, 2, 3, 255).noData, isTrue); // unknown colour is not guessed
  });

  test('rain colours map to the GIBS ranges; "no rain" and "no data" stay apart', () {
    final r = rainFromPixel(0, 118, 78, 255);
    expect(r.label, '0.10–0.11 mm/h');
    expect(r.value, 0.1);
    final heavy = rainFromPixel(255, 122, 26, 255);
    expect(heavy.value, closeTo(2.9854, 1e-9));
    expect(rainWords(heavy.value!), 'Moderate rain');
    final dry = rainFromPixel(191, 191, 191, 0);
    expect(dry.noData, isFalse);
    expect(dry.label, contains('No rain'));
    expect(rainFromPixel(128, 128, 128, 0).noData, isTrue);
    expect(kGpmRateColors.length, 220);
  });
}
