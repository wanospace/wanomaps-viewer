import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/intel/weather_map.dart';

void main() {
  test('legend colours blend between stops; grid runs from the north-west corner', () {
    const ramp = [(0.0, 0xFF000000), (10.0, 0xFFFFFFFF)];
    expect(rampColor(ramp, -5), 0xFF000000);
    expect(rampColor(ramp, 20), 0xFFFFFFFF);
    expect((rampColor(ramp, 5) >> 16) & 0xFF, inInclusiveRange(126, 129));
    final g = gridPoints(110, -2, 120, 4, 3, 2);
    expect(g.length, 6);
    expect(g.first, (110.0, 4.0));
    expect(g.last, (120.0, -2.0));
  });
}
