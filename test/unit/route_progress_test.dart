import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/map/route_panel.dart';
import 'package:wanomaps_viewer/online/online.dart';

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

  test('navigation speaks distance left, the next turn once, arrival, and stays quiet when muted', () {
    // 600 m east, then a right turn (Valhalla type 10) heading south for 100 m
    final line = [
      [117.0, 0.0],
      [117.00539, 0.0],
      [117.00539, -0.0009],
    ];
    final said = <String>[];
    final c = RouteController()
      ..speaker = said.add
      ..useRoute(
        RouteResult(TravelMode.walking, line, 700, 500, const [
          RouteStep('Walk east', 600, 400, 2, 0),
          RouteStep('Turn right', 100, 100, 10, 1),
          RouteStep('Arrive', 0, 0, 4, 2),
        ]),
      )
      ..startNav();
    for (var lon = 117.0; lon <= 117.00539; lon += 0.0001) {
      c.onFix([lon, 0.0]);
    }
    for (var lat = 0.0; lat >= -0.0009; lat -= 0.0001) {
      c.onFix([117.00539, lat]);
    }
    expect(said, [
      '500 metres left',
      '400 metres left',
      '300 metres left',
      '200 metres left',
      'In 50 metres, turn right',
      'turn right now',
      '100 metres left',
      'You have arrived',
    ]);
    c.toggleVoice();
    said.clear();
    c.startNav();
    c.onFix([117.0026, 0.0]);
    c.onFix([117.0031, 0.0]);
    expect(said, isEmpty);
  });
}
