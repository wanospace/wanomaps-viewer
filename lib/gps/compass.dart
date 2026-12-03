/// Which way the phone points: tilt-compensated compass from the accelerometer and magnetometer.
///
/// Runs only while something listens (the map listens while GPS is on). The value is the magnetic
/// heading of the phone's top edge in portrait; the map adds ±90° in landscape. Magnetic declination
/// is under ±2° across Indonesia, well inside the error of a phone compass, so it is not corrected.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sensors_plus/sensors_plus.dart';

class CompassReading {
  const CompassReading(this.heading, this.gravityX, this.gravityY);
  final double heading; // degrees clockwise from north, 0–360 (top edge in portrait)
  final double gravityX, gravityY; // to tell which edge is up in landscape
}

/// Heading of the device y axis from gravity [a] and the magnetic field [e] (Android's
/// getRotationMatrix + getOrientation). Null when the readings are unusable (free fall, magnet nearby).
double? azimuthFrom(List<double> a, List<double> e) {
  final ax = a[0], ay = a[1], az = a[2];
  final ex = e[0], ey = e[1], ez = e[2];
  var hx = ey * az - ez * ay, hy = ez * ax - ex * az, hz = ex * ay - ey * ax;
  final normH = math.sqrt(hx * hx + hy * hy + hz * hz);
  final normA = math.sqrt(ax * ax + ay * ay + az * az);
  if (normH < 0.1 || normA < 1) return null;
  hx /= normH;
  hy /= normH;
  hz /= normH;
  final nx = ax / normA, nz = az / normA;
  final my = nz * hx - nx * hz;
  final deg = math.atan2(hy, my) * 180 / math.pi;
  return (deg + 360) % 360;
}

/// Shortest signed difference b − a in degrees (−180…180).
double angleDelta(double a, double b) => ((b - a + 540) % 360) - 180;

class CompassController extends Notifier<CompassReading?> {
  StreamSubscription<AccelerometerEvent>? _acc;
  StreamSubscription<MagnetometerEvent>? _mag;
  List<double>? _g, _m;
  double? _smoothed;
  int _listeners = 0;

  @override
  CompassReading? build() {
    ref.onDispose(_stop);
    return null;
  }

  /// Start reading (counted; call [release] when done).
  void acquire() {
    if (_listeners++ > 0) return;
    const rate = SensorInterval.uiInterval;
    _acc = accelerometerEventStream(samplingPeriod: rate).listen((e) {
      _g = _lowPass(_g, [e.x, e.y, e.z]);
      _update();
    }, onError: (_) {}, cancelOnError: true);
    _mag = magnetometerEventStream(samplingPeriod: rate).listen((e) {
      _m = _lowPass(_m, [e.x, e.y, e.z]);
      _update();
    }, onError: (_) {}, cancelOnError: true); // no magnetometer: stays null, no arrow from the compass
  }

  void release() {
    if (_listeners == 0) return;
    if (--_listeners == 0) _stop();
  }

  void _stop() {
    _acc?.cancel();
    _mag?.cancel();
    _acc = _mag = null;
    _g = _m = null;
    _smoothed = null;
    _listeners = 0;
    if (ref.mounted) state = null;
  }

  static List<double> _lowPass(List<double>? prev, List<double> v) =>
      prev == null ? v : [for (var i = 0; i < 3; i++) prev[i] + 0.15 * (v[i] - prev[i])];

  void _update() {
    final g = _g, m = _m;
    if (g == null || m == null) return;
    final az = azimuthFrom(g, m);
    if (az == null) return;
    final s = _smoothed;
    final next = s == null ? az : (s + 0.2 * angleDelta(s, az) + 360) % 360;
    _smoothed = next;
    // publish only visible changes: a rebuild per sensor event would waste battery
    if (state == null || angleDelta(state!.heading, next).abs() >= 1) state = CompassReading(next, g[0], g[1]);
  }
}

final compassProvider = NotifierProvider<CompassController, CompassReading?>(CompassController.new);
