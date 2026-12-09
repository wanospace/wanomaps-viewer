/// Weather alerts where the phone is: about every hour (Android WorkManager decides the exact time) the
/// app checks the forecast for the phone's position and notifies storms, heavy rain, heat and bad air in
/// the next hours. Each warning is sent once.
///
/// Position: a fresh fix when Android allows it in the background, otherwise the last fix the app had
/// (saved whenever the app gets one), so alerts follow the phone to wherever the app was last opened.
/// Forecasts are model values, not observations: notifications say "expected".
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:workmanager/workmanager.dart';

import '../app/i18n.dart';
import 'connectors/air.dart';
import 'connectors/weather.dart';
import 'http_cache.dart';

const _task = 'weather-alerts';

/// One warning for the next hours: [key] identifies it so it is sent only once.
typedef WeatherAlert = ({String key, String title, String body});

/// Warnings in the next [hoursAhead] hours of [f] (hours are local wall time of the place), plus bad air now.
List<WeatherAlert> weatherAlerts(WeatherForecast f, AirQuality? air, {required DateTime now, int hoursAhead = 6}) {
  String hh(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:00';
  String day(DateTime t) => '${t.year}-${t.month}-${t.day}';
  final soon = [for (final h in f.hours) if (!h.time.isBefore(now.subtract(const Duration(hours: 1))) && h.time.isBefore(now.add(Duration(hours: hoursAhead)))) h];
  final out = <WeatherAlert>[];
  final storm = soon.where((h) => h.code == 95 || h.code == 96 || h.code == 99).firstOrNull;
  if (storm != null) {
    out.add((
      key: 'storm ${day(storm.time)}',
      title: tr('Thunderstorm expected'),
      body: trf('Around {time} where you are. Find shelter away from tall trees and open fields.', {'time': hh(storm.time)}),
    ));
  }
  final heavy = soon.where((h) => (h.precip ?? 0) >= 10 || h.code == 65 || h.code == 82).firstOrNull;
  if (heavy != null) {
    out.add((
      key: 'rain ${day(heavy.time)}',
      title: tr('Heavy rain expected'),
      body: trf('Around {time}: {mm} mm in an hour. Watch for floods and slippery roads.', {'time': hh(heavy.time), 'mm': (heavy.precip ?? 10).toStringAsFixed(0)}),
    ));
  }
  final hot = soon.where((h) => (h.temp ?? 0) >= 35).firstOrNull;
  if (hot != null) {
    out.add((
      key: 'heat ${day(hot.time)}',
      title: tr('Very hot'),
      body: trf('Up to {t} °C around {time}. Drink water and rest in the shade.', {'t': hot.temp!.toStringAsFixed(0), 'time': hh(hot.time)}),
    ));
  }
  final aqi = air?.aqi;
  if (aqi != null && aqi > 150) {
    out.add((
      key: 'air ${day(now)}',
      title: trf('Air quality: {band}', {'band': tr(aqiBand(aqi).name)}),
      body: '${tr(aqiBand(aqi).advice)} (US AQI $aqi)',
    ));
  }
  return out;
}

/// What the background check needs, in a small file: switched on, language, last fix, warnings sent.
class AlertState {
  AlertState({this.on = false, this.lang = 'en', this.lon, this.lat, this.fixAt, Map<String, String>? sent}) : sent = sent ?? {};
  bool on;
  String lang;
  double? lon, lat;
  DateTime? fixAt;
  final Map<String, String> sent; // warning key → when sent

  static Future<File> _file() async => File(p.join((await getApplicationSupportDirectory()).path, 'weather_alerts.json'));

  static Future<AlertState> load() async {
    try {
      final j = jsonDecode(await (await _file()).readAsString()) as Map<String, dynamic>;
      return AlertState(
        on: j['on'] == true,
        lang: '${j['lang'] ?? 'en'}',
        lon: (j['lon'] as num?)?.toDouble(),
        lat: (j['lat'] as num?)?.toDouble(),
        fixAt: DateTime.tryParse('${j['fixAt']}'),
        sent: ((j['sent'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', '$v')),
      );
    } on Object {
      return AlertState();
    }
  }

  /// Written to a temporary file and renamed: the background check never reads half a file.
  Future<void> save() async {
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({
        'on': on,
        'lang': lang,
        'lon': lon,
        'lat': lat,
        'fixAt': fixAt?.toIso8601String(),
        'sent': sent,
      }));
    await tmp.rename(f.path);
  }
}

DateTime _lastRemember = DateTime(0);

/// Remembers the phone's position for the background check (called when the app gets a fix; writes at
/// most every few minutes or after moving about 2 km).
Future<void> rememberFix(double lon, double lat) async {
  // called for every GPS fix (each second while tracking): no file read in between
  final now = DateTime.now();
  if (now.difference(_lastRemember) < const Duration(minutes: 1)) return;
  _lastRemember = now;
  final s = await AlertState.load();
  final moved = s.lon == null || (s.lon! - lon).abs() > 0.02 || (s.lat! - lat).abs() > 0.02;
  if (!moved && s.fixAt != null && DateTime.now().difference(s.fixAt!) < const Duration(minutes: 10)) return;
  s
    ..lon = lon
    ..lat = lat
    ..fixAt = DateTime.now()
    ..lang = appLanguage;
  await s.save();
}

final _notes = FlutterLocalNotificationsPlugin();

Future<void> _initNotes() => _notes.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));

/// Switches alerts on (asks to show notifications) or off. Returns false when notifications are refused.
Future<bool> setWeatherAlerts(bool on) async {
  final s = await AlertState.load();
  if (on) {
    await _initNotes();
    final ok = await _notes.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    if (ok == false) return false;
    await Workmanager().initialize(alertsDispatcher);
    await Workmanager().registerPeriodicTask(_task, _task,
        frequency: const Duration(hours: 1),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update);
  } else {
    await Workmanager().cancelByUniqueName(_task);
  }
  s
    ..on = on
    ..lang = appLanguage;
  await s.save();
  return true;
}

/// One check: position, forecast and air, then a notification for each new warning. Returns the warnings
/// sent (empty when there is nothing new or no position yet).
Future<List<WeatherAlert>> runAlertCheck({bool force = false}) async {
  final s = await AlertState.load();
  if (!s.on && !force) return const [];
  appLanguage = s.lang;
  try {
    // a fresh position if Android allows one now; otherwise the last one the app saved
    final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 20)));
    s
      ..lon = pos.longitude
      ..lat = pos.latitude
      ..fixAt = DateTime.now();
  } on Object {
    // no background location: keep the saved fix
  }
  // a saved fix from long ago may not be where the phone is now: say so in the notification
  final old = s.fixAt == null || DateTime.now().difference(s.fixAt!) > const Duration(hours: 12);
  final lon = s.lon, lat = s.lat;
  if (lon == null || lat == null) return const [];
  final cache = HttpCache(p.join((await getApplicationCacheDirectory()).path, 'intel'));
  final f = await fetchWeather(cache, lon, lat, force: true);
  AirQuality? air;
  try {
    air = await fetchAir(cache, lon, lat);
  } on Object {
    air = null; // no air value is not a reason to skip weather warnings
  }
  final now = f.now?.time ?? DateTime.now();
  final fresh = [for (final a in weatherAlerts(f, air, now: now)) if (!s.sent.containsKey(a.key)) a];
  if (fresh.isNotEmpty) await _initNotes();
  for (final a in fresh) {
    await _notes.show(
      id: a.key.hashCode & 0x7fffffff,
      title: a.title,
      body: old ? '${a.body} ${tr('(for the last place WanoMaps was opened)')}' : a.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails('weather_alerts', tr('Weather alerts'),
            channelDescription: tr('Storms, heavy rain, heat and bad air expected where you are'),
            importance: Importance.high,
            priority: Priority.high,
            styleInformation: BigTextStyleInformation(a.body)),
      ),
    );
    s.sent[a.key] = DateTime.now().toIso8601String();
  }
  // forget warnings older than two days so the file stays small
  s.sent.removeWhere((_, v) => DateTime.tryParse(v)?.isBefore(DateTime.now().subtract(const Duration(days: 2))) ?? true);
  await s.save();
  return fresh;
}

/// Entry point of the background check (WorkManager starts it in its own isolate).
@pragma('vm:entry-point')
void alertsDispatcher() {
  Workmanager().executeTask((task, _) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await runAlertCheck();
    } on Object {
      // no network or the service did not answer: try again at the next run
    }
    return true;
  });
}
