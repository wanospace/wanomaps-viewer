/// Recorded GPS tracks. Pure Dart.
///
/// Every track is one folder: `points.csv` is appended while recording (one line per fix, so a
/// crash loses at most the last line) and `track.json` holds the summary.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../geo/geodesy.dart';

class TrackPoint {
  const TrackPoint(this.time, this.lat, this.lon, {this.alt, this.accuracy, this.speed, this.segment = 0});
  final DateTime time;
  final double lat, lon;
  final double? alt, accuracy, speed; // m, m, m/s
  final int segment; // a new segment starts after each pause

  List<double> get lonLat => [lon, lat];

  String toCsv() => [
        time.toUtc().toIso8601String(),
        lat.toStringAsFixed(7),
        lon.toStringAsFixed(7),
        alt?.toStringAsFixed(1) ?? '',
        accuracy?.toStringAsFixed(1) ?? '',
        speed?.toStringAsFixed(2) ?? '',
        segment,
      ].join(',');

  static TrackPoint? fromCsv(String line) {
    final p = line.split(',');
    if (p.length < 3) return null;
    final t = DateTime.tryParse(p[0]), lat = double.tryParse(p[1]), lon = double.tryParse(p[2]);
    if (t == null || lat == null || lon == null) return null;
    double? at(int i) => p.length > i ? double.tryParse(p[i]) : null;
    return TrackPoint(t.toLocal(), lat, lon,
        alt: at(3), accuracy: at(4), speed: at(5), segment: p.length > 6 ? int.tryParse(p[6]) ?? 0 : 0);
  }
}

/// Distance and speed statistics. Moving time excludes pauses (gaps between segments).
class TrackStats {
  TrackStats(List<TrackPoint> pts) {
    if (pts.isEmpty) return;
    start = pts.first.time;
    end = pts.last.time;
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1], b = pts[i];
      if (a.segment != b.segment) continue;
      final d = distance(a.lonLat, b.lonLat);
      final dt = b.time.difference(a.time).inMilliseconds / 1000;
      meters += d;
      moving += b.time.difference(a.time);
      final v = b.speed ?? (dt > 0 ? d / dt : 0);
      if (dt > 0 && v.isFinite) maxSpeed = math.max(maxSpeed, v);
    }
  }
  DateTime? start, end;
  double meters = 0, maxSpeed = 0; // m, m/s
  Duration moving = Duration.zero;

  Duration get elapsed => start == null ? Duration.zero : end!.difference(start!);
  double get avgSpeed => moving.inMilliseconds == 0 ? 0 : meters / (moving.inMilliseconds / 1000);
}

String formatSpeed(double mps) => '${(mps * 3.6).toStringAsFixed(1)} km/h';

class Track {
  Track(this.dir, this.json);
  final String dir;
  final Map<String, dynamic> json;

  String get id => '${json['id']}';
  String get name => '${json['name'] ?? 'Track'}';
  String? get projectUid => json['project_uid'] as String?;
  DateTime? get start => DateTime.tryParse('${json['start']}')?.toLocal();
  DateTime? get end => DateTime.tryParse('${json['end']}')?.toLocal();
  double get meters => (json['meters'] as num?)?.toDouble() ?? 0;
  int get pointCount => (json['points'] as num?)?.toInt() ?? 0;
  Duration get moving => Duration(milliseconds: (json['moving_ms'] as num?)?.toInt() ?? 0);
  double get maxSpeed => (json['max_speed'] as num?)?.toDouble() ?? 0;
  double get avgSpeed => moving.inMilliseconds == 0 ? 0 : meters / (moving.inMilliseconds / 1000);
  String get color => '${json['color'] ?? '#D81B60'}';

  File get pointsFile => File('$dir${Platform.pathSeparator}points.csv');

  List<TrackPoint> points() {
    final f = pointsFile;
    if (!f.existsSync()) return [];
    return [for (final l in f.readAsLinesSync()) ?TrackPoint.fromCsv(l)];
  }

  /// GeoJSON feature (MultiLineString when the track was paused).
  Map<String, Object?>? toFeature([List<TrackPoint>? pts]) {
    final p = pts ?? points();
    final segs = <List<List<double>>>[];
    int? seg;
    for (final t in p) {
      if (t.segment != seg) segs.add([]);
      seg = t.segment;
      segs.last.add(t.lonLat);
    }
    segs.removeWhere((s) => s.length < 2);
    if (segs.isEmpty) return null;
    return {
      'type': 'Feature',
      'properties': {'track_id': id, 'name': name, 'color': color},
      'geometry': segs.length == 1
          ? {'type': 'LineString', 'coordinates': segs.single}
          : {'type': 'MultiLineString', 'coordinates': segs},
    };
  }
}

class TrackStore {
  TrackStore(this.root);
  final String root;

  List<Track> list() {
    final d = Directory(root);
    if (!d.existsSync()) return [];
    final out = <Track>[];
    for (final sub in d.listSync().whereType<Directory>()) {
      final f = File('${sub.path}${Platform.pathSeparator}track.json');
      if (!f.existsSync()) continue;
      try {
        final t = Track(sub.path, jsonDecode(f.readAsStringSync()) as Map<String, dynamic>);
        // Never stopped (app killed while recording): the summary is still empty but the points
        // were saved one by one. Rebuild the summary so the track does not look like 0 m.
        if (t.json['end'] == null && t.pointsFile.existsSync() && t.pointsFile.lengthSync() > 0) {
          writeSummary(t, t.points());
        }
        out.add(t);
      } on FormatException {
        // damaged summary: skipped (points.csv is still on disk)
      }
    }
    out.sort((a, b) => (b.start ?? DateTime(0)).compareTo(a.start ?? DateTime(0)));
    return out;
  }

  /// A new, empty track folder for recording.
  Track create({required String name, String? projectUid}) {
    final id = '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(1 << 16).toRadixString(36)}';
    final dir = '$root${Platform.pathSeparator}$id';
    Directory(dir).createSync(recursive: true);
    final t = Track(dir, {'id': id, 'name': name, 'project_uid': projectUid, 'start': DateTime.now().toUtc().toIso8601String()});
    writeSummary(t, const []);
    return t;
  }

  /// Recompute and store the summary from the points file.
  void writeSummary(Track t, List<TrackPoint> pts) {
    final s = TrackStats(pts);
    t.json
      ..['points'] = pts.length
      ..['meters'] = s.meters
      ..['moving_ms'] = s.moving.inMilliseconds
      ..['max_speed'] = s.maxSpeed;
    if (s.start != null) t.json['start'] = s.start!.toUtc().toIso8601String();
    if (s.end != null) t.json['end'] = s.end!.toUtc().toIso8601String();
    final tmp = File('${t.dir}${Platform.pathSeparator}track.json.tmp')..writeAsStringSync(jsonEncode(t.json));
    tmp.renameSync('${t.dir}${Platform.pathSeparator}track.json');
  }

  void rename(Track t, String name) {
    t.json['name'] = name;
    writeSummary(t, t.points());
  }

  void delete(Track t) => Directory(t.dir).deleteSync(recursive: true);
}
