/// Air quality for one place from the Open-Meteo Air Quality API (Copernicus CAMS global model, about
/// 40 km grid; includes smoke from fires). No key; the place is rounded to 0.01° before asking.
///
/// A **model estimate**, not a measurement at a monitoring station. Missing values stay null, never 0.
library;

import 'dart:convert';

import '../http_cache.dart';

const kOpenMeteoAir = 'https://air-quality-api.open-meteo.com/v1/air-quality';

String airUrl(double lon, double lat) {
  String r(double v) => v.toStringAsFixed(2);
  return '$kOpenMeteoAir?latitude=${r(lat)}&longitude=${r(lon)}'
      '&current=us_aqi,pm2_5,pm10,ozone,nitrogen_dioxide,sulphur_dioxide,carbon_monoxide'
      '&hourly=us_aqi&forecast_hours=24&timezone=auto';
}

class AirQuality {
  const AirQuality({required this.time, this.aqi, this.pm25, this.pm10, this.o3, this.no2, this.so2, this.co, this.hours = const [], this.fetchedAt});
  final DateTime time; // local wall time of the place
  final int? aqi; // US AQI
  final double? pm25, pm10, o3, no2, so2, co; // µg/m³
  final List<(DateTime, int?)> hours; // US AQI, next 24 hours
  final DateTime? fetchedAt;
}

AirQuality parseAir(String body, {DateTime? fetchedAt}) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  final c = (j['current'] as Map?)?.cast<String, dynamic>();
  if (c == null) throw const FormatException('no current air quality');
  double? d(String k) => (c[k] as num?)?.toDouble();
  final h = (j['hourly'] as Map?)?.cast<String, dynamic>();
  final times = (h?['time'] as List?) ?? const [];
  final values = (h?['us_aqi'] as List?) ?? const [];
  return AirQuality(
    time: DateTime.parse('${c['time']}'),
    aqi: (c['us_aqi'] as num?)?.round(),
    pm25: d('pm2_5'),
    pm10: d('pm10'),
    o3: d('ozone'),
    no2: d('nitrogen_dioxide'),
    so2: d('sulphur_dioxide'),
    co: d('carbon_monoxide'),
    hours: [for (var i = 0; i < times.length && i < values.length; i++) (DateTime.parse('${times[i]}'), (values[i] as num?)?.round())],
    fetchedAt: fetchedAt,
  );
}

Future<AirQuality> fetchAir(HttpCache cache, double lon, double lat, {bool force = false}) async {
  final body = await cache.get(airUrl(lon, lat), maxAge: const Duration(minutes: 60), force: force);
  return parseAir(body.text, fetchedAt: body.fetchedAt);
}

/// US AQI band: English name (translated in the UI), advice and colour (EPA bands).
({String name, String advice, int color}) aqiBand(int? aqi) => switch (aqi) {
      null => (name: 'Unknown', advice: 'No value for this place right now.', color: 0xFF9E9E9E),
      <= 50 => (name: 'Good', advice: 'Air is fine for everyone.', color: 0xFF2E9E4F),
      <= 100 => (name: 'Moderate', advice: 'Fine for most people; very sensitive people may want to take it easy outdoors.', color: 0xFFD8B21E),
      <= 150 => (name: 'Unhealthy for sensitive groups', advice: 'Children, older people and people with asthma or heart disease: limit long or hard work outdoors.', color: 0xFFF08A24),
      <= 200 => (name: 'Unhealthy', advice: 'Everyone: limit long or hard work outdoors; consider a mask (N95).', color: 0xFFD63B30),
      <= 300 => (name: 'Very unhealthy', advice: 'Avoid work outdoors where you can; wear an N95 mask outside.', color: 0xFF8E3A8E),
      _ => (name: 'Hazardous', advice: 'Stay indoors with windows closed; wear an N95 mask if you must go out.', color: 0xFF7E1F2A),
    };
