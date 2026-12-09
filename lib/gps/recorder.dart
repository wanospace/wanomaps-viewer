import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../geo/geodesy.dart';
import '../projects/project_library.dart';
import '../userdata/providers.dart';
import '../userdata/track.dart';
import 'location.dart';

enum RecStatus { idle, recording, paused }

class RecorderState {
  const RecorderState({this.status = RecStatus.idle, this.track, this.points = const [], this.rejected = 0});
  final RecStatus status;
  final Track? track;
  final List<TrackPoint> points;
  final int rejected; // fixes dropped for poor accuracy

  TrackStats get stats => TrackStats(points);
}

/// Records real GPS fixes into a track. Each accepted fix is appended to `points.csv` at once.
/// Filters: accuracy ≤ [maxAccuracy] m, and a new point only after ≥ 3 m or ≥ 15 s (keeps files
/// small and battery use low without losing the shape of the path).
class TrackRecorder extends Notifier<RecorderState> {
  static const maxAccuracy = 40.0;
  int _segment = 0;
  IOSink? _sink;
  final _pts = <TrackPoint>[]; // shared with the state (append-only while recording)

  @override
  RecorderState build() {
    ref.listen(locationProvider, (prev, next) {
      final p = next.position;
      if (p != null && p != prev?.position) _onFix(p);
    });
    ref.onDispose(() => _sink?.close());
    return const RecorderState();
  }

  Future<String?> start(String name) async {
    if (state.status != RecStatus.idle) return null;
    final ok = await ref.read(locationProvider.notifier).hold('track');
    if (!ok) return ref.read(locationProvider).statusText;
    final store = await ref.read(trackStoreProvider.future);
    final t = store.create(name: name, projectUid: ref.read(openProjectProvider)?.uid);
    _sink = t.pointsFile.openWrite(mode: FileMode.append);
    _segment = 0;
    _pts.clear();
    state = RecorderState(status: RecStatus.recording, track: t, points: _pts);
    return null;
  }

  void pause() {
    if (state.status != RecStatus.recording) return;
    state = RecorderState(status: RecStatus.paused, track: state.track, points: state.points, rejected: state.rejected);
  }

  void resume() {
    if (state.status != RecStatus.paused) return;
    _segment++;
    state = RecorderState(status: RecStatus.recording, track: state.track, points: state.points, rejected: state.rejected);
  }

  /// Stop and save. Tracks with fewer than 2 points are discarded.
  Future<Track?> stop() async {
    final t = state.track;
    if (t == null) return null;
    await _sink?.flush();
    await _sink?.close();
    _sink = null;
    final store = await ref.read(trackStoreProvider.future);
    final pts = t.points();
    _pts.clear();
    state = const RecorderState();
    // back to a normal location stream (no notification), unless a route still needs it
    await ref.read(locationProvider.notifier).release('track');
    if (pts.length < 2) {
      store.delete(t);
      return null;
    }
    store.writeSummary(t, pts);
    ref.read(tracksVersionProvider.notifier).bump();
    return t;
  }

  void _onFix(Position p) {
    if (state.status != RecStatus.recording || _sink == null) return;
    if (p.accuracy > maxAccuracy) {
      state = RecorderState(status: state.status, track: state.track, points: state.points, rejected: state.rejected + 1);
      return;
    }
    final pt = TrackPoint(
      p.timestamp.toLocal(),
      p.latitude,
      p.longitude,
      alt: p.altitude == 0 ? null : p.altitude,
      accuracy: p.accuracy,
      speed: p.speed >= 0 ? p.speed : null,
      segment: _segment,
    );
    final last = state.points.isEmpty ? null : state.points.last;
    if (last != null && last.segment == _segment) {
      final d = distance(last.lonLat, pt.lonLat);
      final dt = pt.time.difference(last.time).inSeconds;
      if (d < 3 && dt < 15) return;
    }
    _sink!.writeln(pt.toCsv());
    _sink!.flush();
    _pts.add(pt);
    state = RecorderState(status: state.status, track: state.track, points: _pts, rejected: state.rejected);
  }
}

final recorderProvider = NotifierProvider<TrackRecorder, RecorderState>(TrackRecorder.new);
