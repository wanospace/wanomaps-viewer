import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/intel/connectors/air.dart';
import 'package:wanomaps_viewer/intel/connectors/weather.dart';
import 'package:wanomaps_viewer/intel/weather_alerts.dart';

void main() {
  test('alerts: storm and heavy rain in the next 6 hours, bad air; nothing for later or calm hours', () {
    final now = DateTime(2026, 12, 9, 10);
    WeatherHour h(int hour, {int? code, double? mm, double? temp}) => WeatherHour(time: DateTime(2026, 12, 9, hour), code: code, precip: mm, temp: temp);
    WeatherForecast f(List<WeatherHour> hours) => WeatherForecast(lat: 0, lon: 0, utcOffset: Duration.zero, zone: 'WITA', now: null, hours: hours, days: const []);
    final calm = weatherAlerts(f([h(11, code: 2, mm: 0, temp: 31), h(20, code: 95)]), null, now: now);
    expect(calm, isEmpty); // the storm at 20:00 is more than 6 hours away
    final bad = weatherAlerts(f([h(12, code: 95, mm: 4), h(14, code: 63, mm: 12), h(13, temp: 36)]),
        AirQuality(time: now, aqi: 180), now: now);
    expect(bad.map((a) => a.key.split(' ').first), ['storm', 'rain', 'heat', 'air']);
    expect(bad.first.body, contains('12:00'));
  });
}
