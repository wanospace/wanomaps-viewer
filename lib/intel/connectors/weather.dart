/// Weather forecast for one place from Open-Meteo (weather models: ECMWF, DWD ICON, NOAA GFS and others,
/// "best match" for the location). No key.
///
/// Privacy: only the place asked about is sent, rounded to 0.01° (about 1 km) — the forecast grid is
/// coarser than that anyway. Nothing else is sent.
///
/// Everything here is a **forecast from a model**, including "now": it is not a measurement at a
/// weather station. Missing values stay missing (null), never 0.
library;

import 'dart:convert';

import '../dataset.dart';
import '../http_cache.dart';

const kOpenMeteoForecast = 'https://api.open-meteo.com/v1/forecast';

const weatherDataset = DatasetDef(
  id: 'weather',
  name: 'Weather forecast (Open-Meteo)',
  category: DataCategory.weather,
  kind: DataKind.forecast,
  type: DataType.points,
  description: 'Forecast for the centre of the map: weather, temperature, chance of rain, rain amount and wind — '
      'next 24 hours and 3 days. Ask for it when you need it; it is not drawn on the map.',
  provider: 'Open-Meteo (national weather services\' models: ECMWF, DWD ICON, NOAA GFS and others)',
  license: 'CC BY 4.0 — free API for non-commercial use',
  coverage: 'Global',
  resolution: 'Model grid, about 2–25 km depending on the model',
  period: 'Now and the next 3 days',
  updateFrequency: 'Models run several times a day; the app keeps an answer for 30 minutes',
  limitations: [
    'A model forecast, not a measurement — local showers and thunderstorms in particular can come earlier, later '
        'or somewhere else.',
    '"Now" is also from the model, not from a weather station.',
    'Chance of rain is the probability of at least 0.1 mm in that hour; it is not the share of the area.',
    'For official warnings follow BMKG.',
  ],
  sourceUrl: 'https://open-meteo.com/',
);

class WeatherNow {
  const WeatherNow({required this.time, this.temp, this.humidity, this.precip, this.cloud, this.wind, this.windDir, this.code});
  final DateTime time; // local wall time of the place
  final double? temp, humidity, precip, cloud, wind, windDir;
  final int? code;
}

class WeatherHour {
  const WeatherHour({required this.time, this.temp, this.precip, this.prob, this.code});
  final DateTime time;
  final double? temp, precip;
  final int? prob, code;
}

class WeatherDay {
  const WeatherDay({required this.date, this.code, this.tmin, this.tmax, this.precip, this.prob});
  final DateTime date;
  final int? code, prob;
  final double? tmin, tmax, precip;
}

class WeatherForecast {
  const WeatherForecast({
    required this.lat,
    required this.lon,
    required this.utcOffset,
    required this.zone,
    required this.now,
    required this.hours,
    required this.days,
    this.elevation,
    this.fetchedAt,
    this.fromCache = false,
    this.stale = false,
  });
  final double lat, lon;
  final double? elevation;
  final Duration utcOffset;
  final String zone; // WIB / WITA / WIT, else the provider's abbreviation
  final WeatherNow? now;
  final List<WeatherHour> hours;
  final List<WeatherDay> days;
  final DateTime? fetchedAt;
  final bool fromCache, stale;
}

/// Rounded to 0.01° so a precise position never leaves the phone.
String weatherUrl(double lon, double lat) {
  String r(double v) => v.toStringAsFixed(2);
  return '$kOpenMeteoForecast?latitude=${r(lat)}&longitude=${r(lon)}'
      '&current=temperature_2m,relative_humidity_2m,precipitation,weather_code,cloud_cover,wind_speed_10m,wind_direction_10m'
      '&hourly=temperature_2m,precipitation_probability,precipitation,weather_code'
      '&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,precipitation_probability_max'
      '&timezone=auto&forecast_days=3&forecast_hours=24&wind_speed_unit=kmh';
}

String zoneName(Duration offset, String abbreviation) => switch (offset.inMinutes) {
      420 => 'WIB',
      480 => 'WITA',
      540 => 'WIT',
      _ => abbreviation,
    };

double? _d(Object? v) => v is num ? v.toDouble() : null;
int? _i(Object? v) => v is num ? v.round() : null;
Object? _at(Object? list, int i) => list is List && i < list.length ? list[i] : null;

/// Parses an Open-Meteo answer. Throws [ConnectorException] when it is not a forecast.
WeatherForecast parseWeather(String body, {DateTime? fetchedAt, bool fromCache = false, bool stale = false}) {
  final Object? j;
  try {
    j = jsonDecode(body);
  } on FormatException {
    throw ConnectorException('The weather service sent an unreadable answer.');
  }
  if (j is! Map) throw ConnectorException('The weather service sent an unreadable answer.');
  if (j['error'] == true) throw ConnectorException('Weather service: ${j['reason'] ?? 'error'}');
  final offset = Duration(seconds: _i(j['utc_offset_seconds']) ?? 0);
  WeatherNow? now;
  final c = j['current'];
  if (c is Map && DateTime.tryParse('${c['time']}') != null) {
    now = WeatherNow(
      time: DateTime.parse('${c['time']}'),
      temp: _d(c['temperature_2m']),
      humidity: _d(c['relative_humidity_2m']),
      precip: _d(c['precipitation']),
      cloud: _d(c['cloud_cover']),
      wind: _d(c['wind_speed_10m']),
      windDir: _d(c['wind_direction_10m']),
      code: _i(c['weather_code']),
    );
  }
  final hours = <WeatherHour>[];
  final h = j['hourly'];
  if (h is Map && h['time'] is List) {
    final times = h['time'] as List;
    for (var i = 0; i < times.length; i++) {
      final t = DateTime.tryParse('${times[i]}');
      if (t == null) continue;
      hours.add(WeatherHour(
        time: t,
        temp: _d(_at(h['temperature_2m'], i)),
        precip: _d(_at(h['precipitation'], i)),
        prob: _i(_at(h['precipitation_probability'], i)),
        code: _i(_at(h['weather_code'], i)),
      ));
    }
  }
  final days = <WeatherDay>[];
  final d = j['daily'];
  if (d is Map && d['time'] is List) {
    final times = d['time'] as List;
    for (var i = 0; i < times.length; i++) {
      final t = DateTime.tryParse('${times[i]}');
      if (t == null) continue;
      days.add(WeatherDay(
        date: t,
        code: _i(_at(d['weather_code'], i)),
        tmin: _d(_at(d['temperature_2m_min'], i)),
        tmax: _d(_at(d['temperature_2m_max'], i)),
        precip: _d(_at(d['precipitation_sum'], i)),
        prob: _i(_at(d['precipitation_probability_max'], i)),
      ));
    }
  }
  if (now == null && hours.isEmpty && days.isEmpty) throw ConnectorException('The weather service sent no forecast.');
  return WeatherForecast(
    lat: _d(j['latitude']) ?? 0,
    lon: _d(j['longitude']) ?? 0,
    elevation: _d(j['elevation']),
    utcOffset: offset,
    zone: zoneName(offset, '${j['timezone_abbreviation'] ?? ''}'),
    now: now,
    hours: hours,
    days: days,
    fetchedAt: fetchedAt,
    fromCache: fromCache,
    stale: stale,
  );
}

Future<WeatherForecast> fetchWeather(HttpCache cache, double lon, double lat, {bool force = false}) async {
  final body = await cache.get(weatherUrl(lon, lat), maxAge: const Duration(minutes: 30), force: force);
  return parseWeather(body.text, fetchedAt: body.fetchedAt, fromCache: body.fromCache, stale: body.stale);
}

/// WMO weather interpretation codes (as used by Open-Meteo) → English text (translated in the UI).
String weatherText(int? code) => switch (code) {
      null => 'Unknown',
      0 => 'Clear sky',
      1 => 'Mainly clear',
      2 => 'Partly cloudy',
      3 => 'Overcast',
      45 || 48 => 'Fog',
      51 || 53 || 55 => 'Drizzle',
      56 || 57 => 'Freezing drizzle',
      61 => 'Light rain',
      63 => 'Rain',
      65 => 'Heavy rain',
      66 || 67 => 'Freezing rain',
      71 || 73 || 75 || 77 => 'Snow',
      80 => 'Light showers',
      81 => 'Showers',
      82 => 'Violent showers',
      85 || 86 => 'Snow showers',
      95 => 'Thunderstorm',
      96 || 99 => 'Thunderstorm with hail',
      _ => 'Unknown',
    };

/// Compass point the wind comes from.
String windFrom(double? deg) {
  if (deg == null) return '';
  const names = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
  return names[((deg % 360) / 45).round() % 8];
}
