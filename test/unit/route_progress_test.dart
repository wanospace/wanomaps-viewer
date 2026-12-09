import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/map/route_panel.dart';

void main() {
  test('route progress counts down along the line and measures how far off it a fix is', () {
    // east 0.01° then north 0.01° near the equator: two legs of ~1.1 km
    final line = [
      [117.0, 0.0],
      [117.01, 0.0],
      [117.01, 0.01],
    ];
    final cum = cumulativeLengths(line);
    expect(cum.last, closeTo(2219, 15));

    final start = progressOnLine(line, cum, [117.0, 0.0]);
    expect(start.along, closeTo(0, 1));

    // halfway up the second leg, 20 m east of it
    final p = progressOnLine(line, cum, [117.01018, 0.005]);
    expect(p.seg, 1);
    expect(cum.last - p.along, closeTo(553, 10));
    expect(p.off, closeTo(20, 2));

    // a search from the second leg never matches back onto the first
    expect(progressOnLine(line, cum, [117.005, 0.0], from: 1).seg, 1);
  });
}
