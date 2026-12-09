import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/settings.dart';
import 'package:geolocator/geolocator.dart';

/// Real device location through the platform's fused provider (no simulated positions).
enum GpsStatus { off, starting, active, serviceDisabled, denied, deniedForever, error }

class GpsState {
  const GpsState({this.status = GpsStatus.off, this.position, this.message = '', this.background = false});
  final GpsStatus status;
  final Position? position;
  final String message;
  final bool background; // foreground-service notification active (keeps running when locked)

  bool get hasFix => position != null && status == GpsStatus.active;

  /// Heading only when moving: the platform's course is meaningless while standing still.
  double? get heading {
    final p = position;
    if (p == null || p.heading < 0 || p.speed < 0.7) return null;
    return p.heading;
  }

  String get statusText => switch (status) {
        GpsStatus.off => 'GPS off',
        GpsStatus.starting => 'Waiting for GPS…',
        GpsStatus.active => position == null ? 'Waiting for GPS fix…' : '±${position!.accuracy.round()} m',
        GpsStatus.serviceDisabled => 'Location is turned off on this device',
        GpsStatus.denied => 'Location permission denied',
        GpsStatus.deniedForever => 'Location permission blocked — allow it in Android settings',
        GpsStatus.error => message.isEmpty ? 'GPS error' : message,
      };

  GpsState copyWith({GpsStatus? status, Position? position, String? message, bool? background}) => GpsState(
        status: status ?? this.status,
        position: position ?? this.position,
        message: message ?? this.message,
        background: background ?? this.background,
      );
}

class LocationController extends Notifier<GpsState> {
  StreamSubscription<Position>? _sub;
  StreamSubscription<ServiceStatus>? _serviceSub;
  AppLifecycleListener? _life;
  bool _pausedByApp = false;
  bool _notice = false; // the running notification is the track one
  final _holders = <String>{}; // 'track', 'route': who needs GPS with the screen locked

  /// Keep GPS running with the screen locked (foreground-service notification) for [who].
  Future<bool> hold(String who) async {
    _holders.add(who);
    final ok = await start(background: true);
    if (!ok) _holders.remove(who);
    return ok;
  }

  /// [who] no longer needs background GPS; back to normal viewing GPS when nobody does.
  Future<void> release(String who) async {
    if (!_holders.remove(who) || _holders.isNotEmpty) return;
    await start();
  }

  @override
  GpsState build() {
    // Viewing GPS stops while the app is in the background (saves battery); a recording keeps its
    // foreground service and is never paused here.
    _life = AppLifecycleListener(
      onHide: () {
        if (_sub != null && !state.background) {
          _pausedByApp = true;
          stop();
        }
      },
      onShow: () {
        if (_pausedByApp) {
          _pausedByApp = false;
          start();
        }
      },
    );
    ref.onDispose(() {
      _sub?.cancel();
      _serviceSub?.cancel();
      _life?.dispose();
    });
    return const GpsState();
  }

  /// Ask for permission if needed and start the position stream. Returns true when running.
  Future<bool> start({bool background = false}) async {
    background = background || _holders.isNotEmpty; // a plain start never drops a recording or navigation
    final track = _holders.contains('track');
    if (state.status == GpsStatus.active && state.background == background && _sub != null && _notice == track) return true;
    _notice = track;
    state = state.copyWith(status: GpsStatus.starting);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        state = state.copyWith(status: GpsStatus.serviceDisabled);
        _watchService();
        return false;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied) {
        state = state.copyWith(status: GpsStatus.denied);
        return false;
      }
      if (perm == LocationPermission.deniedForever) {
        state = state.copyWith(status: GpsStatus.deniedForever);
        return false;
      }
      await _sub?.cancel();
      // Battery saver (viewing only): a fix every 3 s and only after 3 m of movement. Recording always
      // uses every fix, the track would be wrong otherwise.
      final saver = !background && ref.read(settingsProvider).batterySaver;
      final settings = AndroidSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: saver ? 3 : 0,
        intervalDuration: Duration(seconds: saver ? 3 : 1),
        // With a foreground-service notification Android keeps delivering fixes while the screen
        // is locked or the app is in the background — needed for tracking, not for plain viewing.
        foregroundNotificationConfig: background
            ? ForegroundNotificationConfig(
                notificationTitle: track ? 'WanoMaps is recording a track' : 'WanoMaps is navigating',
                notificationText: track
                    ? 'GPS stays on while recording. Stop the track in WanoMaps to end it.'
                    : 'GPS stays on for the route. Stop the route in WanoMaps to end it.',
                notificationChannelName: 'Track recording',
                enableWakeLock: true,
                setOngoing: true,
              )
            : null,
      );
      _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
        (p) => state = GpsState(status: GpsStatus.active, position: p, background: background),
        onError: (Object e) =>
            state = state.copyWith(status: e is LocationServiceDisabledException ? GpsStatus.serviceDisabled : GpsStatus.error, message: '$e'),
      );
      state = GpsState(status: GpsStatus.active, position: state.position, background: background);
      _watchService();
      return true;
    } catch (e) {
      state = state.copyWith(status: GpsStatus.error, message: '$e');
      return false;
    }
  }

  void _watchService() {
    _serviceSub ??= Geolocator.getServiceStatusStream().listen((s) {
      if (s == ServiceStatus.disabled) {
        state = state.copyWith(status: GpsStatus.serviceDisabled);
      } else if (state.status == GpsStatus.serviceDisabled) {
        start(background: state.background);
      }
    });
  }

  /// Re-applies the GPS settings (battery saver) to a running viewing stream.
  Future<void> applySettings() async {
    if (_sub == null || state.background) return;
    await stop();
    await start();
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    state = GpsState(position: state.position);
  }

  Future<void> openSettings() async {
    if (state.status == GpsStatus.serviceDisabled) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }
}

final locationProvider = NotifierProvider<LocationController, GpsState>(LocationController.new);
