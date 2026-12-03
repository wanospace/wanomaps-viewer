import 'package:test/test.dart';
import 'package:wanomaps_viewer/gps/compass.dart';
import 'package:wanomaps_viewer/gps/smooth_position.dart';

void main() {
  test('compass azimuth of the phone top edge', () {
    // phone flat, screen up (gravity on +z). Field: north horizontal + down component (northern hemisphere-like).
    // Top edge pointing north: field along +y.
    expect(azimuthFrom([0, 0, 9.8], [0, 30, -20]), closeTo(0, 0.5));
    // top edge pointing east: north is to the left of the phone (−x)
    expect(azimuthFrom([0, 0, 9.8], [-30, 0, -20]), closeTo(90, 0.5));
    // top edge pointing west: north on the right (+x)
    expect(azimuthFrom([0, 0, 9.8], [30, 0, -20]), closeTo(270, 0.5));
    // held upright (gravity on +y), back camera facing south → top edge projection undefined-ish but still a number
    expect(azimuthFrom([0, 0, 0], [0, 30, -20]), isNull);
    expect(angleDelta(350, 10), closeTo(20, 1e-9));
    expect(angleDelta(10, 350), closeTo(-20, 1e-9));
  });

  test('drawn position glides to the new fix over one interval and never past it', () {
    final s = SmoothPosition();
    final t0 = DateTime(2026, 1, 1, 8);
    s.setFix(117.0, 0.5, 5, t0);
    expect(s.lon, 117.0); // first fix drawn at once
    final t1 = t0.add(const Duration(seconds: 1));
    s.setFix(117.0001, 0.5, 5, t1); // ~11 m east, 1 s later
    expect(s.lon, 117.0); // not jumped
    s.step(t1.add(const Duration(milliseconds: 500)));
    expect(s.lon, closeTo(117.00005, 1e-9)); // half way
    s.step(t1.add(const Duration(seconds: 3)));
    expect(s.lon, closeTo(117.0001, 1e-12)); // arrives, does not overshoot
    expect(s.animating, isFalse);
    // a long jump (GPS back after a gap) is drawn at once
    s.setFix(117.01, 0.5, 5, t1.add(const Duration(seconds: 4)));
    expect(s.lon, 117.01);
  });

  test('heading turns the short way round', () {
    final s = SmoothPosition();
    s.setFix(117, 0.5, 5, DateTime(2026));
    s.targetHeading = 350;
    expect(s.heading, 350);
    s.targetHeading = 10;
    s.step(DateTime(2026));
    expect(s.heading, closeTo(356, 0.01)); // 350 + 0.3 × 20, through north
    for (var i = 0; i < 40; i++) {
      s.step(DateTime(2026));
    }
    expect(s.heading, closeTo(10, 0.6));
  });
}
