import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/intel/connectors/air.dart';

void main() {
  test('air quality is parsed, missing values stay missing, bands follow the US AQI', () {
    final a = parseAir('{"current":{"time":"2026-12-09T10:00","us_aqi":57,"pm2_5":18.4,"pm10":null},'
        '"hourly":{"time":["2026-12-09T10:00","2026-12-09T11:00"],"us_aqi":[57,null]}}');
    expect(a.aqi, 57);
    expect(a.pm25, 18.4);
    expect(a.pm10, isNull);
    expect(a.hours.last.$2, isNull);
    expect(aqiBand(50).name, 'Good');
    expect(aqiBand(57).name, 'Moderate');
    expect(aqiBand(151).name, 'Unhealthy');
    expect(aqiBand(null).name, 'Unknown');
    expect(airUrl(117.4712, 0.1349), contains('latitude=0.13&longitude=117.47'));
  });
}
