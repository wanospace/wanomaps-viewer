import 'package:test/test.dart';
import 'package:wanomaps_viewer/geo/elevation.dart';

void main() {
  test('Terrarium decoding', () {
    expect(terrariumHeight(128, 0, 0), 0);
    expect(terrariumHeight(128, 100, 128), closeTo(100.5, 1e-9));
    expect(terrariumHeight(127, 255, 0), -1);
  });

  test('climb ignores small wobble', () {
    final c = Climb([100, 101, 99, 102, 110, 108, 120, 115, 100], threshold: 3);
    expect(c.min, 99);
    expect(c.max, 120);
    expect(c.ascent, 20); // 100 → 110 → 120 (wobble under 3 m not counted)
    expect(c.descent, 20); // 120 → 115 → 100
    expect(Climb([null, null]).hasData, isFalse);
  });

  test('resample keeps distances and ends at the last point', () {
    final pts = [(lon: 117.0, lat: 0.0, alt: 10.0), (lon: 117.01, lat: 0.0, alt: 20.0)]; // ~1113 m
    final r = resample(pts, 100);
    expect(r.first.distance, 0);
    expect(r[1].distance, 100);
    expect(r.last.distance, closeTo(1113.2, 1));
    expect(r.last.lon, 117.01);
    expect(r[2].gps, 10.0);
  });
}
