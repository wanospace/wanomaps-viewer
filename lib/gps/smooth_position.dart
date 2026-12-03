/// Glides the drawn GPS position between fixes instead of jumping once a second.
///
/// Only the drawing is smoothed: recorded tracks, coordinates and distances always use the real fixes.
/// The dot moves from where it is drawn to the new fix over about one fix interval, so it never runs
/// ahead of the last real position (no prediction).
library;

import 'dart:math' as math;

import 'compass.dart' show angleDelta;

class SmoothPosition {
  SmoothPosition({this.snapMetres = 250});

  /// A jump longer than this is drawn at once (first fix, GPS back after a gap).
  final double snapMetres;

  double? lon, lat, accuracy; // drawn now
  double? heading; // drawn now, degrees
  double? _targetHeading;

  double _fromLon = 0, _fromLat = 0, _fromAcc = 0;
  double _toLon = 0, _toLat = 0, _toAcc = 0;
  DateTime? _start, _lastFix;
  Duration _duration = Duration.zero;

  bool get hasPosition => lon != null;

  /// True while the position or heading still has to move.
  bool get animating =>
      (_start != null) || (heading != null && _targetHeading != null && angleDelta(heading!, _targetHeading!).abs() > 0.5);

  void clear() {
    lon = lat = accuracy = heading = _targetHeading = null;
    _start = _lastFix = null;
  }

  /// A new real fix arrived at [now].
  void setFix(double fixLon, double fixLat, double fixAccuracy, DateTime now) {
    final interval = _lastFix == null ? Duration.zero : now.difference(_lastFix!);
    _lastFix = now;
    if (lon == null || _metres(lon!, lat!, fixLon, fixLat) > snapMetres || interval == Duration.zero) {
      lon = _toLon = fixLon;
      lat = _toLat = fixLat;
      accuracy = _toAcc = fixAccuracy;
      _start = null;
      return;
    }
    _fromLon = lon!;
    _fromLat = lat!;
    _fromAcc = accuracy ?? fixAccuracy;
    _toLon = fixLon;
    _toLat = fixLat;
    _toAcc = fixAccuracy;
    // about one fix interval, so the dot keeps moving until the next fix arrives
    final ms = interval.inMilliseconds.clamp(250, 1500);
    _duration = Duration(milliseconds: ms);
    _start = now;
  }

  /// Where the arrow should point (null = no arrow). Turns are smoothed in [step].
  set targetHeading(double? h) {
    _targetHeading = h;
    if (h == null) {
      heading = null;
    } else {
      heading ??= h;
    }
  }

  /// Advance the drawing to [now]. Returns true when something moved.
  bool step(DateTime now) {
    var moved = false;
    final s = _start;
    if (s != null) {
      final t = (now.difference(s).inMicroseconds / math.max(1, _duration.inMicroseconds)).clamp(0.0, 1.0);
      lon = _fromLon + (_toLon - _fromLon) * t;
      lat = _fromLat + (_toLat - _fromLat) * t;
      accuracy = _fromAcc + (_toAcc - _fromAcc) * t;
      if (t >= 1) _start = null;
      moved = true;
    }
    final h = heading, th = _targetHeading;
    if (h != null && th != null) {
      final d = angleDelta(h, th);
      if (d.abs() > 0.5) {
        heading = (h + d * 0.3 + 360) % 360; // eases into the new direction over a few frames
        moved = true;
      } else if (d != 0) {
        heading = th;
        moved = true;
      }
    }
    return moved;
  }

  static double _metres(double lon1, double lat1, double lon2, double lat2) {
    final kx = 111320 * math.cos(lat1 * math.pi / 180);
    final dx = (lon2 - lon1) * kx, dy = (lat2 - lat1) * 110574;
    return math.sqrt(dx * dx + dy * dy);
  }
}
